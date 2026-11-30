package com.vectevo.deep_sky_server;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.vectevo.deep_sky_server.blob.BlobController;
import com.vectevo.deep_sky_server.blob.BlobService;
import com.vectevo.deep_sky_server.config.DeepSkyProperties;
import com.vectevo.deep_sky_server.config.PublicEndpointRateLimiter;
import com.vectevo.deep_sky_server.config.SecurityConfig;
import com.vectevo.deep_sky_server.pairing.DeviceAuthLookup;
import com.vectevo.deep_sky_server.shared.Ed25519SignatureVerifier;
import com.vectevo.deep_sky_server.shared.GlobalExceptionHandler;
import java.nio.charset.StandardCharsets;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.Signature;
import java.time.Instant;
import java.util.Arrays;
import java.util.Base64;
import java.util.NoSuchElementException;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

/**
 * WebMvc security & contract tests for {@link BlobController} (`S5-SRV-01`, `AR-04`, `G5-04`, `ADR-0014`).
 */
@WebMvcTest(controllers = {BlobController.class})
@Import({SecurityConfig.class, PublicEndpointRateLimiter.class, GlobalExceptionHandler.class})
@EnableConfigurationProperties(DeepSkyProperties.class)
class BlobControllerWebMvcTest {

	@Autowired
	private MockMvc mockMvc;

	@Autowired
	private PublicEndpointRateLimiter rateLimiter;

	@MockitoBean
	private DeviceAuthLookup deviceAuthLookup;

	@MockitoBean
	private BlobService blobService;

	private UUID coupleId;
	private UUID unapprovedDeviceId;
	private UUID approvedDeviceId;
	private KeyPair unapprovedKp;
	private KeyPair approvedKp;
	private String nonceB64;

	@BeforeEach
	void setUp() throws Exception {
		rateLimiter.reset();
		coupleId = UUID.randomUUID();
		unapprovedDeviceId = UUID.randomUUID();
		approvedDeviceId = UUID.randomUUID();
		unapprovedKp = KeyPairGenerator.getInstance("Ed25519").generateKeyPair();
		approvedKp = KeyPairGenerator.getInstance("Ed25519").generateKeyPair();
		nonceB64 = Ed25519SignatureVerifier.encodeBase64Url(new byte[24]);

		when(deviceAuthLookup.findActiveDevice(unapprovedDeviceId))
				.thenReturn(Optional.of(new DeviceAuthLookup.ActiveDeviceKey(
						coupleId, unapprovedDeviceId, rawPub(unapprovedKp), false)));
		when(deviceAuthLookup.findActiveDevice(approvedDeviceId))
				.thenReturn(Optional.of(new DeviceAuthLookup.ActiveDeviceKey(
						coupleId, approvedDeviceId, rawPub(approvedKp), true)));
		when(deviceAuthLookup.consumeNonceIfUnused(any(), anyString(), any())).thenReturn(true);
	}

	@Test
	void unapprovedDeviceIsRejectedWith403OnAllBlobEndpoints() throws Exception {
		UUID blobId = UUID.randomUUID();
		byte[] body = new byte[64];

		mockMvc.perform(signed(
						put("/api/v1/blobs/" + blobId)
								.contentType(MediaType.APPLICATION_OCTET_STREAM)
								.header("X-Blob-Key-Epoch", "1")
								.header("X-Blob-Nonce", nonceB64)
								.content(body),
						unapprovedDeviceId, unapprovedKp, body))
				.andExpect(status().isForbidden())
				.andExpect(jsonPath("$.code").value("FORBIDDEN"));

		mockMvc.perform(signed(get("/api/v1/blobs/" + blobId), unapprovedDeviceId, unapprovedKp, new byte[0]))
				.andExpect(status().isForbidden());

		mockMvc.perform(signed(delete("/api/v1/blobs/" + blobId), unapprovedDeviceId, unapprovedKp, new byte[0]))
				.andExpect(status().isForbidden());
	}

	@Test
	void approvedDeviceCanPutGetNotModifiedAndDeleteBlob() throws Exception {
		UUID blobId = UUID.randomUUID();
		byte[] body = new byte[64];
		body[0] = 7;
		String sha = Ed25519SignatureVerifier.sha256Hex(body);

		when(blobService.putBlob(any(), eq(blobId), eq(1), eq(nonceB64), eq(body)))
				.thenReturn(new BlobService.BlobUploadResult(blobId, 1, 64L, sha, Instant.now(), true));
		when(blobService.getBlob(any(), eq(blobId)))
				.thenReturn(new BlobService.BlobDownload(blobId, 1, nonceB64, sha, body));

		mockMvc.perform(signed(
						put("/api/v1/blobs/" + blobId)
								.contentType(MediaType.APPLICATION_OCTET_STREAM)
								.header("X-Blob-Key-Epoch", "1")
								.header("X-Blob-Nonce", nonceB64)
								.content(body),
						approvedDeviceId, approvedKp, body))
				.andExpect(status().isCreated())
				.andExpect(jsonPath("$.blobId").value(blobId.toString()))
				.andExpect(jsonPath("$.sha256Ciphertext").value(sha));

		mockMvc.perform(signed(get("/api/v1/blobs/" + blobId), approvedDeviceId, approvedKp, new byte[0]))
				.andExpect(status().isOk())
				.andExpect(header().string(HttpHeaders.ETAG, "\"" + sha + "\""))
				.andExpect(header().string(HttpHeaders.CACHE_CONTROL, "private, max-age=31536000, immutable"))
				.andExpect(header().string("X-Blob-Key-Epoch", "1"))
				.andExpect(header().string("X-Blob-Nonce", nonceB64))
				.andExpect(content().bytes(body));

		mockMvc.perform(signed(
						get("/api/v1/blobs/" + blobId).header(HttpHeaders.IF_NONE_MATCH, "\"" + sha + "\""),
						approvedDeviceId, approvedKp, new byte[0]))
				.andExpect(status().isNotModified())
				.andExpect(header().string(HttpHeaders.ETAG, "\"" + sha + "\""));

		mockMvc.perform(signed(delete("/api/v1/blobs/" + blobId), approvedDeviceId, approvedKp, new byte[0]))
				.andExpect(status().isNoContent());
	}

	@Test
	void invalidBlobIdAndForeignBlobReturn400And404() throws Exception {
		byte[] body = new byte[32];

		mockMvc.perform(signed(
						put("/api/v1/blobs/not-a-uuid")
								.contentType(MediaType.APPLICATION_OCTET_STREAM)
								.header("X-Blob-Key-Epoch", "1")
								.header("X-Blob-Nonce", nonceB64)
								.content(body),
						approvedDeviceId, approvedKp, body))
				.andExpect(status().isBadRequest());

		UUID foreignBlobId = UUID.randomUUID();
		when(blobService.getBlob(any(), eq(foreignBlobId)))
				.thenThrow(new NoSuchElementException("Blob not found"));

		mockMvc.perform(signed(get("/api/v1/blobs/" + foreignBlobId), approvedDeviceId, approvedKp, new byte[0]))
				.andExpect(status().isNotFound());
	}

	private static MockHttpServletRequestBuilder signed(
			MockHttpServletRequestBuilder builder, UUID deviceId, KeyPair kp, byte[] body) throws Exception {
		String ts = Long.toString(Instant.now().getEpochSecond());
		String nonce = UUID.randomUUID().toString().replace("-", "") + "abcd";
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
}
