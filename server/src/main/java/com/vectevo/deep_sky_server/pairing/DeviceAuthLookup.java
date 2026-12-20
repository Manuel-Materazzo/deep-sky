package com.vectevo.deep_sky_server.pairing;

import com.vectevo.deep_sky_server.shared.DeviceMemberSlotLookup;
import java.time.Instant;
import java.util.HashMap;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * Public boundary exposed by `pairing` for `config.DeviceAuthFilter` (`ADR-0004`)
 * and `push.PushService` (`ADR-0013`).
 */
@Service
public class DeviceAuthLookup implements DeviceMemberSlotLookup {

	private final DeviceRepository deviceRepository;
	private final CoupleRepository coupleRepository;
	private final RequestNonceRepository requestNonceRepository;

	public DeviceAuthLookup(
			DeviceRepository deviceRepository,
			CoupleRepository coupleRepository,
			RequestNonceRepository requestNonceRepository) {
		this.deviceRepository = deviceRepository;
		this.coupleRepository = coupleRepository;
		this.requestNonceRepository = requestNonceRepository;
	}

	public record ActiveDeviceKey(UUID coupleId, UUID deviceId, byte[] authPublicKey, boolean approved) {}

	@Override
	@Transactional(readOnly = true)
	public Map<UUID, String> findMemberSlotsByCoupleId(UUID coupleId) {
		Map<UUID, String> slots = new HashMap<>();
		for (DeviceEntity device : deviceRepository.findAllByCoupleIdOrderByCreatedAtAsc(coupleId)) {
			if (device.getMemberSlot() != null) {
				slots.put(device.getId(), device.getMemberSlot());
			}
		}
		return Map.copyOf(slots);
	}

	@Transactional(readOnly = true)
	public Optional<ActiveDeviceKey> findActiveDevice(UUID deviceId) {
		return deviceRepository.findById(deviceId)
				.filter(device -> device.getRevokedAt() == null)
				.flatMap(device -> coupleRepository.findById(device.getCoupleId())
						.filter(couple -> couple.getUnpairedAt() == null)
						.map(couple -> new ActiveDeviceKey(
								device.getCoupleId(),
								device.getId(),
								device.getAuthPublicKey(),
								device.getApprovedAt() != null)));
	}

	@Transactional
	public boolean consumeNonceIfUnused(UUID deviceId, String nonce, Instant expiresAt) {
		return requestNonceRepository.insertIfAbsent(deviceId, nonce, expiresAt) == 1;
	}

	@Transactional(readOnly = true)
	public int getCurrentKeyEpoch(UUID coupleId) {
		return coupleRepository.findById(coupleId)
				.map(CoupleEntity::getCurrentKeyEpoch)
				.orElse(1);
	}

	/**
	 * Atomically reserves {@code deltaBytes} against the couple's storage quota ({@code AU-21}).
	 */
	@Transactional
	public boolean tryReserveStorageBytes(UUID coupleId, long deltaBytes, long maxCoupleStorageBytes) {
		return coupleRepository.tryReserveStorageBytes(coupleId, deltaBytes, maxCoupleStorageBytes) == 1;
	}

	/**
	 * Atomically releases {@code deltaBytes} back to the couple's storage quota ({@code S5-SRV-01}).
	 */
	@Transactional
	public void releaseStorageBytes(UUID coupleId, long deltaBytes) {
		if (deltaBytes > 0) {
			coupleRepository.releaseStorageBytes(coupleId, deltaBytes);
		}
	}
}
