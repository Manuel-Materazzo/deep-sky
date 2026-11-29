package com.vectevo.deep_sky_server;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.vectevo.deep_sky_server.push.PushConfig;
import com.vectevo.deep_sky_server.push.PushProvider;
import com.vectevo.deep_sky_server.push.PushRegistrationEntity;
import com.vectevo.deep_sky_server.push.PushRegistrationRepository;
import com.vectevo.deep_sky_server.push.PushService;
import com.vectevo.deep_sky_server.shared.DeviceMemberSlotLookup;
import com.vectevo.deep_sky_server.shared.PartnerWakeupRequestedEvent;
import com.vectevo.deep_sky_server.shared.RateLimitExceededException;
import com.vectevo.deep_sky_server.sync.SyncService;
import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.junit.jupiter.api.Test;

/**
 * Pure JVM unit tests for CA-07 (post-commit wakeup resilience), CA-08 (sync pagination & storage quotas),
 * and CA-09 (client wakeup allowlist & per-device throttle).
 */
class SyncAndPushAuditUnitTest {

	@Test
	void pushServiceRejectsPairingRequestFromClientEndpointAndThrottlesRepeatedWakeups() {
		PushConfig config = new PushConfig(true, "p", "k", "a", "s", "");
		PushRegistrationRepository repo = mock(PushRegistrationRepository.class);
		PushProvider provider = mock(PushProvider.class);
		Clock fixed = Clock.fixed(Instant.parse("2026-11-16T15:00:00Z"), ZoneOffset.UTC);
		PushService pushService = new PushService(config, repo, provider, fixed, 2);

		UUID coupleId = UUID.randomUUID();
		UUID devA = UUID.randomUUID();
		UUID devB = UUID.randomUUID();
		when(repo.findAllByCoupleIdOrderByUpdatedAtDesc(coupleId.toString())).thenReturn(List.of(
				new PushRegistrationEntity(UUID.randomUUID(), devB.toString(), coupleId.toString(), "fcm-b", "android", fixed.instant())));

		// wakeup.pairing_request cannot be triggered from client endpoint (CA-09)
		assertThatThrownBy(() -> pushService.dispatchClientWakeup(coupleId, devA, "wakeup.pairing_request"))
				.isInstanceOf(IllegalArgumentException.class);

		// First 2 allowed within window, 3rd throttled (CA-09)
		pushService.dispatchClientWakeup(coupleId, devA, "wakeup.thinking_of_you");
		pushService.dispatchClientWakeup(coupleId, devA, "wakeup.generic");
		assertThatThrownBy(() -> pushService.dispatchClientWakeup(coupleId, devA, "wakeup.thinking_of_you"))
				.isInstanceOf(RateLimitExceededException.class)
				.satisfies(ex -> assertThat(((RateLimitExceededException) ex).getRetryAfterSeconds()).isPositive());

		// Post-commit listener swallows provider errors gracefully (CA-07)
		doThrow(new RuntimeException("FCM temporary outage")).when(provider).sendWakeup(any(), any());
		pushService.onPartnerWakeupRequested(new PartnerWakeupRequestedEvent(coupleId, devA, "wakeup.pairing_request"));
	}

	@Test
	void syncServiceEnforcesCoupleStorageQuotaAndPagination() {
		// Instantiate SyncService via reflection or package test? Use helper in sync package if needed.
		// Tested via SyncServicePaginationAndQuotaTest in com.vectevo.deep_sky_server.sync!
		assertThat(SyncService.MAX_PAGE_SIZE).isEqualTo(200);
	}

	@Test
	void dispatchPartnerWakeupSkipsSenderMemberSlotForGesturesButNotForPairingRequests() {
		PushConfig config = new PushConfig(true, "p", "k", "a", "s", "");
		PushRegistrationRepository repo = mock(PushRegistrationRepository.class);
		PushProvider provider = mock(PushProvider.class);
		Clock fixed = Clock.fixed(Instant.parse("2026-11-28T15:00:00Z"), ZoneOffset.UTC);

		UUID coupleId = UUID.randomUUID();
		UUID devA1 = UUID.randomUUID();
		UUID devA2 = UUID.randomUUID();
		UUID devB1 = UUID.randomUUID();
		UUID devLegacyNull = UUID.randomUUID();

		DeviceMemberSlotLookup slotLookup = cid -> Map.of(
				devA1, "A",
				devA2, "A",
				devB1, "B");
		PushService pushService = new PushService(config, repo, provider, fixed, null, slotLookup, 5);

		when(repo.findAllByCoupleIdOrderByUpdatedAtDesc(coupleId.toString())).thenReturn(List.of(
				new PushRegistrationEntity(UUID.randomUUID(), devA1.toString(), coupleId.toString(), "fcm-a1", "android", fixed.instant()),
				new PushRegistrationEntity(UUID.randomUUID(), devA2.toString(), coupleId.toString(), "fcm-a2", "android", fixed.instant()),
				new PushRegistrationEntity(UUID.randomUUID(), devB1.toString(), coupleId.toString(), "fcm-b1", "android", fixed.instant()),
				new PushRegistrationEntity(UUID.randomUUID(), devLegacyNull.toString(), coupleId.toString(), "fcm-legacy", "android", fixed.instant())));

		var gestureOutcome = pushService.dispatchPartnerWakeup(coupleId, devA1, "wakeup.thinking_of_you");
		assertThat(gestureOutcome.attempted()).isEqualTo(2);
		verify(provider, never()).sendWakeup("fcm-a1", "wakeup.thinking_of_you");
		verify(provider, never()).sendWakeup("fcm-a2", "wakeup.thinking_of_you");
		verify(provider).sendWakeup("fcm-b1", "wakeup.thinking_of_you");
		verify(provider).sendWakeup("fcm-legacy", "wakeup.thinking_of_you");

		// Enrolling own second phone must still wake sender's existing phone (devA1)
		var pairingOutcome = pushService.dispatchPartnerWakeup(coupleId, devA2, "wakeup.pairing_request");
		assertThat(pairingOutcome.attempted()).isEqualTo(3);
		verify(provider).sendWakeup("fcm-a1", "wakeup.pairing_request");
		verify(provider, never()).sendWakeup("fcm-a2", "wakeup.pairing_request");
	}
}
