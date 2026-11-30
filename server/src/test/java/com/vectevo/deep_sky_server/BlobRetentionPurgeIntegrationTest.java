package com.vectevo.deep_sky_server;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.vectevo.deep_sky_server.config.PublicEndpointRateLimiter;
import com.vectevo.deep_sky_server.pairing.PairingCleanupService;
import com.vectevo.deep_sky_server.shared.Ed25519SignatureVerifier;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.SecureRandom;
import java.security.Signature;
import java.time.Instant;
import java.util.Arrays;
import java.util.Base64;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.testcontainers.service.connection.ServiceConnection;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;
import org.testcontainers.postgresql.PostgreSQLContainer;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;

/**
 * Regression for R35-03: the AU-20 retention purge must succeed for couples that own encrypted blobs,
 * delete their {@code encrypted_blobs} rows before devices (FK {@code uploader_device_id}), and remove
 * the ciphertext files and couple directory after commit (`AU-20`, `S5-SRV-01`, `S5-QA-01`, `ADR-0014`).
 */
@SpringBootTest
@Testcontainers
@AutoConfigureMockMvc
@ActiveProfiles("test")
class BlobRetentionPurgeIntegrationTest {

	@Container
	@ServiceConnection
	static final PostgreSQLContainer postgres = new PostgreSQLContainer("postgres:17-alpine");

	private static final Path BLOB_DIR = createTempDir();

	@DynamicPropertySource
	static void blobProperties(DynamicPropertyRegistry registry) {
		registry.add("deepsky.blobs.dir", () -> BLOB_DIR.toString());
	}

	@Autowired
	private MockMvc mockMvc;

	@Autowired
	private ObjectMapper objectMapper;

	@Autowired
	private PublicEndpointRateLimiter rateLimiter;

	@Autowired
	private PairingCleanupService cleanupService;

	@Autowired
	private JdbcTemplate jdbc;

	@BeforeEach
	void resetRateLimiter() {
		rateLimiter.reset();
	}

	@Test
	void purgeUnpairedCouplesRemovesBlobRowsFilesAndDirectoryAndDoesNotBlockOtherCouples() throws Exception {
		DeviceActor withBlob = createCoupleAndDevice("Purge-Phone-A");
		DeviceActor withoutBlob = createCoupleAndDevice("Purge-Phone-B");
		UUID blobId = UUID.randomUUID();
		uploadBlob(withBlob, blobId);

		Path coupleDir = BLOB_DIR.resolve(withBlob.coupleId.toString());
		Path binFile = coupleDir.resolve(blobId + ".bin");
		assertThat(binFile).isRegularFile();

		for (DeviceActor actor : new DeviceActor[] {withBlob, withoutBlob}) {
			jdbc.update("UPDATE couples SET unpaired_at = now() - interval '400 days' WHERE id = ?", actor.coupleId);
		}

		int purged = cleanupService.purgeUnpairedCouples(Instant.now().minusSeconds(86400));

		assertThat(purged).isGreaterThanOrEqualTo(2);
		for (DeviceActor actor : new DeviceActor[] {withBlob, withoutBlob}) {
			assertThat(count("couples WHERE id = ?", actor.coupleId)).isZero();
			assertThat(count("devices WHERE couple_id = ?", actor.coupleId)).isZero();
			assertThat(count("encrypted_blobs WHERE couple_id = ?", actor.coupleId)).isZero();
		}
		assertThat(binFile).doesNotExist();
		assertThat(coupleDir).doesNotExist();
	}

	@Test
	void purgeOrphanNeverPairedCouplesRemovesBlobRowsFilesAndDirectory() throws Exception {
		// A lone INVITE_INIT creator device may upload blobs before the partner ever joins, so the
		// orphan path can also encounter encrypted_blobs rows (`CA-17`, `AU-20`).
		DeviceActor orphan = createCoupleAndDevice("Purge-Orphan");
		UUID blobId = UUID.randomUUID();
		uploadBlob(orphan, blobId);
		Path coupleDir = BLOB_DIR.resolve(orphan.coupleId.toString());
		Path binFile = coupleDir.resolve(blobId + ".bin");
		assertThat(binFile).isRegularFile();

		jdbc.update("DELETE FROM pairing_invites WHERE couple_id = ?", orphan.coupleId);
		jdbc.update("UPDATE couples SET created_at = now() - interval '3 days' WHERE id = ?", orphan.coupleId);

		int purged = cleanupService.purgeOrphanNeverPairedCouples(Instant.now().minusSeconds(86400));

		assertThat(purged).isGreaterThanOrEqualTo(1);
		assertThat(count("couples WHERE id = ?", orphan.coupleId)).isZero();
		assertThat(count("devices WHERE couple_id = ?", orphan.coupleId)).isZero();
		assertThat(count("encrypted_blobs WHERE couple_id = ?", orphan.coupleId)).isZero();
		assertThat(binFile).doesNotExist();
		assertThat(coupleDir).doesNotExist();
	}

	private int count(String fromWhere, UUID id) {
		Integer n = jdbc.queryForObject("SELECT count(*) FROM " + fromWhere, Integer.class, id);
		return n == null ? 0 : n;
	}

	private void uploadBlob(DeviceActor actor, UUID blobId) throws Exception {
		byte[] ciphertext = randomBytes(256);
		mockMvc.perform(signed(
						put("/api/v1/blobs/" + blobId)
								.contentType(MediaType.APPLICATION_OCTET_STREAM)
								.header("X-Blob-Key-Epoch", "1")
								.header("X-Blob-Nonce", b64(randomBytes(24)))
								.content(ciphertext),
						actor.deviceId, actor.authKp, ciphertext))
				.andExpect(status().isCreated());
	}

	private record DeviceActor(UUID coupleId, UUID deviceId, KeyPair authKp) {}

	private DeviceActor createCoupleAndDevice(String label) throws Exception {
		KeyPair recoveryKp = KeyPairGenerator.getInstance("Ed25519").generateKeyPair();
		KeyPair deviceKp = KeyPairGenerator.getInstance("Ed25519").generateKeyPair();
		String body = objectMapper.writeValueAsString(new java.util.LinkedHashMap<String, String>() {{
			put("deviceLabel", label);
			put("deviceAuthPublicKeyB64", b64(rawPub(deviceKp)));
			put("deviceKemPublicKeyB64", b64(randomBytes(32)));
			put("recoveryAuthPublicKeyB64", b64(rawPub(recoveryKp)));
		}});
		MvcResult res = mockMvc.perform(post("/api/v1/pairing/invites")
						.contentType(MediaType.APPLICATION_JSON)
						.content(body))
				.andExpect(status().isCreated())
				.andReturn();
		JsonNode json = objectMapper.readTree(res.getResponse().getContentAsString());
		return new DeviceActor(
				UUID.fromString(json.get("coupleId").asText()),
				UUID.fromString(json.get("deviceId").asText()),
				deviceKp);
	}

	private static MockHttpServletRequestBuilder signed(
			MockHttpServletRequestBuilder builder, UUID deviceId, KeyPair kp, byte[] body) throws Exception {
		String ts = Long.toString(Instant.now().getEpochSecond());
		String nonce = UUID.randomUUID().toString().replace("-", "") + "xyzw";
		var mockReq = builder.buildRequest(new org.springframework.mock.web.MockServletContext());
		String canonical = String.join("\n", mockReq.getMethod().toUpperCase(), mockReq.getRequestURI(), ts, nonce,
				Ed25519SignatureVerifier.sha256Hex(body));
		Signature sig = Signature.getInstance("Ed25519");
		sig.initSign(kp.getPrivate());
		sig.update(canonical.getBytes(StandardCharsets.UTF_8));
		return builder
				.header("X-Device-Id", deviceId.toString())
				.header("X-Timestamp", ts)
				.header("X-Nonce", nonce)
				.header("X-Signature", b64(sig.sign()));
	}

	private static String b64(byte[] bytes) {
		return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
	}

	private static byte[] rawPub(KeyPair kp) {
		byte[] encoded = kp.getPublic().getEncoded();
		return Arrays.copyOfRange(encoded, encoded.length - 32, encoded.length);
	}

	private static byte[] randomBytes(int len) {
		byte[] out = new byte[len];
		new SecureRandom().nextBytes(out);
		return out;
	}

	private static Path createTempDir() {
		try {
			return Files.createTempDirectory("deepsky-purge-blobs-");
		} catch (java.io.IOException ex) {
			throw new java.io.UncheckedIOException(ex);
		}
	}
}
