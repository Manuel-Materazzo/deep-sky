package com.vectevo.deep_sky_server.shared;

import java.util.Map;
import java.util.UUID;

/**
 * ArchUnit-safe boundary exposed by {@code pairing} for {@code push} to resolve
 * device {@code memberSlot} assignments without introducing a package cycle ({@code ADR-0013}).
 */
public interface DeviceMemberSlotLookup {
	Map<UUID, String> findMemberSlotsByCoupleId(UUID coupleId);
}
