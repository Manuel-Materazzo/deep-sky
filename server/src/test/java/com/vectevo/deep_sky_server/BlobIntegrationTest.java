package com.vectevo.deep_sky_server;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.vectevo.deep_sky_server.config.PublicEndpointRateLimiter;
import com.vectevo.deep_sky_server.shared.Ed25519SignatureVerifier;
import java.nio.charset.StandardCharsets;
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
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;
import org.testcontainers.postgresql.PostgreSQLContainer;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;

/**
 * Full Postgres 17 integration tests for `V8__encrypted_blobs.sql` and `/api/v1/blobs/{blobId}`
 * (`S5-SRV-01`, `S5-QA-01`, `ADR-0014`).
 */
@SpringBootTest
@Testcontainers
@AutoConfigureMockMvc
@ActiveProfiles("test")
class BlobIntegrationTest {

	@Container
	@ServiceConnection
	static final PostgreSQLContainer postgres = new PostgreSQLContainer("postgres:17-alpine");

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
	void encryptedBlobUploadDownloadIdorIsolationAndDeleteFlow() throws Exception {
		// Create Couple 1 (Device A1) and Couple 2 (Device A2)
		DeviceActor couple1 = createCoupleAndDevice("Couple1-Phone");
		DeviceActor couple2 = createCoupleAndDevice("Couple2-Phone");

		UUID blobId = UUID.randomUUID();
		byte[] nonce = randomBytes(24);
		String nonceB64 = Base64.getUrlEncoder().withoutPadding().encodeToString(nonce);
		byte[] ciphertext = randomBytes(256);
		String expectedSha = Ed25519SignatureVerifier.sha256Hex(ciphertext);

		// 1. Couple 1 uploads encrypted blob -> 201 Created
		mockMvc.perform(signed(
						put("/api/v1/blobs/" + blobId)
								.contentType(MediaType.APPLICATION_OCTET_STREAM)
								.header("X-Blob-Key-Epoch", "1")
								.header("X-Blob-Nonce", nonceB64)
								.content(ciphertext),
						couple1.deviceId, couple1.authKp, ciphertext))
				.andExpect(status().isCreated())
				.andExpect(jsonPath("$.blobId").value(blobId.toString()))
				.andExpect(jsonPath("$.sizeBytes").value(256))
				.andExpect(jsonPath("$.sha256Ciphertext").value(expectedSha));

		// 2. Idempotent replay -> 200 OK
		mockMvc.perform(signed(
						put("/api/v1/blobs/" + blobId)
								.contentType(MediaType.APPLICATION_OCTET_STREAM)
								.header("X-Blob-Key-Epoch", "1")
								.header("X-Blob-Nonce", nonceB64)
								.content(ciphertext),
						couple1.deviceId, couple1.authKp, ciphertext))
				.andExpect(status().isOk())
				.andExpect(jsonPath("$.sha256Ciphertext").value(expectedSha));

		// 3. Couple 1 downloads blob -> 200 OK with ETag, and 304 on If-None-Match
		mockMvc.perform(signed(get("/api/v1/blobs/" + blobId), couple1.deviceId, couple1.authKp, new byte[0]))
				.andExpect(status().isOk())
				.andExpect(header().string(HttpHeaders.ETAG, "\"" + expectedSha + "\""))
				.andExpect(header().string("X-Blob-Key-Epoch", "1"))
				.andExpect(header().string("X-Blob-Nonce", nonceB64))
				.andExpect(content().bytes(ciphertext));

		mockMvc.perform(signed(
						get("/api/v1/blobs/" + blobId).header(HttpHeaders.IF_NONE_MATCH, "\"" + expectedSha + "\""),
						couple1.deviceId, couple1.authKp, new byte[0]))
				.andExpect(status().isNotModified());

		// 4. Couple 2 cannot read, overwrite, or delete Couple 1's blob (IDOR isolation)
		mockMvc.perform(signed(get("/api/v1/blobs/" + blobId), couple2.deviceId, couple2.authKp, new byte[0]))
				.andExpect(status().isNotFound());
		mockMvc.perform(signed(
						put("/api/v1/blobs/" + blobId)
								.contentType(MediaType.APPLICATION_OCTET_STREAM)
								.header("X-Blob-Key-Epoch", "1")
								.header("X-Blob-Nonce", nonceB64)
								.content(ciphertext),
						couple2.deviceId, couple2.authKp, ciphertext))
				.andExpect(status().isConflict());
		mockMvc.perform(signed(delete("/api/v1/blobs/" + blobId), couple2.deviceId, couple2.authKp, new byte[0]))
				.andExpect(status().isNotFound());

		// 5. Couple 1 deletes blob -> 204 No Content, subsequent GET -> 404
		mockMvc.perform(signed(delete("/api/v1/blobs/" + blobId), couple1.deviceId, couple1.authKp, new byte[0]))
				.andExpect(status().isNoContent());
		mockMvc.perform(signed(get("/api/v1/blobs/" + blobId), couple1.deviceId, couple1.authKp, new byte[0]))
				.andExpect(status().isNotFound());
	}

	@Test
	void bodyLimitRaisedForBlobPutOnlyAndOtherRoutesStayAtOneMiB() throws Exception {
		// `ADR-0014` Consequences, `AU-14`: only PUT /api/v1/blobs/{uuid} may exceed 1 MiB.
		DeviceActor actor = createCoupleAndDevice("Limit-Phone");
		byte[] overOneMiB = new byte[1024 * 1024 + 1];
		Arrays.fill(overOneMiB, (byte) 'a');

		// Non-blob authenticated route stays at 1 MiB -> 413
		mockMvc.perform(signed(
						post("/api/v1/sync/envelopes")
								.contentType(MediaType.APPLICATION_JSON)
								.content(overOneMiB),
						actor.deviceId, actor.authKp, overOneMiB))
				.andExpect(status().isPayloadTooLarge());

		// Extra path segment is not a blob upload route -> still 1 MiB -> 413
		mockMvc.perform(signed(
						put("/api/v1/blobs/" + UUID.randomUUID() + "/y")
								.contentType(MediaType.APPLICATION_OCTET_STREAM)
								.content(overOneMiB),
						actor.deviceId, actor.authKp, overOneMiB))
				.andExpect(status().isPayloadTooLarge());
		mockMvc.perform(signed(
						put("/api/v1/blobs/x/y")
								.contentType(MediaType.APPLICATION_OCTET_STREAM)
								.content(overOneMiB),
						actor.deviceId, actor.authKp, overOneMiB))
				.andExpect(status().isPayloadTooLarge());

		// A different method on the blob path (POST) does not get the blob limit either
		mockMvc.perform(signed(
						post("/api/v1/blobs/" + UUID.randomUUID())
								.contentType(MediaType.APPLICATION_OCTET_STREAM)
								.content(overOneMiB),
						actor.deviceId, actor.authKp, overOneMiB))
				.andExpect(status().isPayloadTooLarge());
	}

	@Test
	void blobPutAboveOneMiBButBelowMaxBlobBytesIsAcceptedFromApprovedDevice() throws Exception {
		DeviceActor actor = createCoupleAndDevice("BigBlob-Phone");
		UUID blobId = UUID.randomUUID();
		byte[] ciphertext = randomBytes(1024 * 1024 + 4096);
		String nonceB64 = Base64.getUrlEncoder().withoutPadding().encodeToString(randomBytes(24));

		mockMvc.perform(signed(
						put("/api/v1/blobs/" + blobId)
								.contentType(MediaType.APPLICATION_OCTET_STREAM)
								.header("X-Blob-Key-Epoch", "1")
								.header("X-Blob-Nonce", nonceB64)
								.content(ciphertext),
						actor.deviceId, actor.authKp, ciphertext))
				.andExpect(status().isCreated())
				.andExpect(jsonPath("$.sizeBytes").value(ciphertext.length));
	}

	private record DeviceActor(UUID coupleId, UUID deviceId, KeyPair authKp) {}

	private DeviceActor createCoupleAndDevice(String displayName) throws Exception {
		KeyPair recoveryAuthKp = KeyPairGenerator.getInstance("Ed25519").generateKeyPair();
		KeyPair deviceAuthKp = KeyPairGenerator.getInstance("Ed25519").generateKeyPair();
		String body = objectMapper.writeValueAsString(new java.util.LinkedHashMap<>() {{
			put("deviceLabel", displayName);
			put("deviceAuthPublicKeyB64", Base64.getUrlEncoder().withoutPadding().encodeToString(rawPub(deviceAuthKp)));
			put("deviceKemPublicKeyB64", Base64.getUrlEncoder().withoutPadding().encodeToString(randomBytes(32)));
			put("recoveryAuthPublicKeyB64", Base64.getUrlEncoder().withoutPadding().encodeToString(rawPub(recoveryAuthKp)));
		}});

		MvcResult res = mockMvc.perform(post("/api/v1/pairing/invites")
						.contentType(MediaType.APPLICATION_JSON)
						.content(body))
				.andExpect(status().isCreated())
				.andReturn();
		JsonNode json = objectMapper.readTree(res.getResponse().getContentAsString());
		UUID coupleId = UUID.fromString(json.get("coupleId").asText());
		UUID deviceId = UUID.fromString(json.get("deviceId").asText());
		assertThat(coupleId).isNotNull();
		return new DeviceActor(coupleId, deviceId, deviceAuthKp);
	}

	private static MockHttpServletRequestBuilder signed(
			MockHttpServletRequestBuilder builder, UUID deviceId, KeyPair kp, byte[] body) throws Exception {
		String ts = Long.toString(Instant.now().getEpochSecond());
		String nonce = UUID.randomUUID().toString().replace("-", "") + "xyzw";
		var mockReq = builder.buildRequest(new org.springframework.mock.web.MockServletContext());
		String uri = mockReq.getRequestURI();
		String method = mockReq.getMethod().toUpperCase();
		String canonical = String.join("\n", method, uri, ts, nonce, Ed25519SignatureVerifier.sha256Hex(body));
		Signature sig = Signature.getInstance("Ed25519");
		sig.initSign(kp.getPrivate());
		sig.update(canonical.getBytes(StandardCharsets.UTF_8));
		String sigB64 = Base64.getUrlEncoder().withoutPadding().encodeToString(sig.sign());
		return builder
				.header("X-Device-Id", deviceId.toString())
				.header("X-Timestamp", ts)
				.header("X-Nonce", nonce)
				.header("X-Signature", sigB64);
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
}
