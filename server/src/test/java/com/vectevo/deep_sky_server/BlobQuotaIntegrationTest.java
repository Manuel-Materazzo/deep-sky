package com.vectevo.deep_sky_server;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.vectevo.deep_sky_server.config.PublicEndpointRateLimiter;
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
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;
import org.testcontainers.postgresql.PostgreSQLContainer;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;

/**
 * HTTP-level proof that the per-couple storage quota yields 507 {@code COUPLE_STORAGE_QUOTA_EXCEEDED}
 * on blob PUT (`S5-SRV-01`, `S5-QA-01`, `AD-07`, `ADR-0014`). Quota is lowered to 2048 bytes (blob max 1024).
 */
@SpringBootTest
@Testcontainers
@AutoConfigureMockMvc
@ActiveProfiles("test")
class BlobQuotaIntegrationTest {

	@Container
	@ServiceConnection
	static final PostgreSQLContainer postgres = new PostgreSQLContainer("postgres:17-alpine");

	private static final Path BLOB_DIR = createTempDir();

	@DynamicPropertySource
	static void blobProperties(DynamicPropertyRegistry registry) {
		registry.add("deepsky.blobs.dir", () -> BLOB_DIR.toString());
		registry.add("deepsky.quotas.max-blob-bytes", () -> "1024");
		registry.add("deepsky.quotas.max-couple-storage-bytes", () -> "2048");
	}

	@Autowired
	private MockMvc mockMvc;

	@Autowired
	private ObjectMapper objectMapper;

	@Autowired
	private PublicEndpointRateLimiter rateLimiter;

	@BeforeEach
	void resetRateLimiter() {
		rateLimiter.reset();
	}

	@Test
	void blobPutBeyondCoupleQuotaReturns507WithQuotaCode() throws Exception {
		KeyPair authKp = KeyPairGenerator.getInstance("Ed25519").generateKeyPair();
		KeyPair recoveryKp = KeyPairGenerator.getInstance("Ed25519").generateKeyPair();
		String invite = objectMapper.writeValueAsString(new java.util.LinkedHashMap<String, String>() {{
			put("deviceLabel", "Quota-Phone");
			put("deviceAuthPublicKeyB64", b64(rawPub(authKp)));
			put("deviceKemPublicKeyB64", b64(randomBytes(32)));
			put("recoveryAuthPublicKeyB64", b64(rawPub(recoveryKp)));
		}});
		MvcResult res = mockMvc.perform(post("/api/v1/pairing/invites")
						.contentType(MediaType.APPLICATION_JSON)
						.content(invite))
				.andExpect(status().isCreated())
				.andReturn();
		JsonNode json = objectMapper.readTree(res.getResponse().getContentAsString());
		UUID deviceId = UUID.fromString(json.get("deviceId").asText());

		putBlob(deviceId, authKp, UUID.randomUUID(), randomBytes(1000)).andExpect(status().isCreated());
		putBlob(deviceId, authKp, UUID.randomUUID(), randomBytes(1000)).andExpect(status().isCreated());

		putBlob(deviceId, authKp, UUID.randomUUID(), randomBytes(1000))
				.andExpect(status().is(507))
				.andExpect(jsonPath("$.code").value("COUPLE_STORAGE_QUOTA_EXCEEDED"));
	}

	private ResultActions putBlob(UUID deviceId, KeyPair kp, UUID blobId, byte[] ciphertext) throws Exception {
		return mockMvc.perform(signed(
				put("/api/v1/blobs/" + blobId)
						.contentType(MediaType.APPLICATION_OCTET_STREAM)
						.header("X-Blob-Key-Epoch", "1")
						.header("X-Blob-Nonce", b64(randomBytes(24)))
						.content(ciphertext),
				deviceId, kp, ciphertext));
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
			return Files.createTempDirectory("deepsky-quota-blobs-");
		} catch (java.io.IOException ex) {
			throw new java.io.UncheckedIOException(ex);
		}
	}
}
