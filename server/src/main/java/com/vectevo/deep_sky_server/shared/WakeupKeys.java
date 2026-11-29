package com.vectevo.deep_sky_server.shared;

import java.util.Set;

/**
 * Generic wakeup localization keys shared by `sync` (hint validation) and `push` (dispatch)
 * so neither module depends on the other for the allowlist (`CA-09`, `ADR-0013`, `R34-I5`).
 */
public final class WakeupKeys {

	/** Keys a client may request via `POST /push/wakeup` or `wakeupHint`. */
	public static final Set<String> CLIENT_TRIGGERABLE_KEYS = Set.of(
			"wakeup.generic",
			"wakeup.thinking_of_you",
			"wakeup.new_moment",
			"wakeup.capsule_ready",
			"wakeup.daily_prompt");

	/** Every key the server may dispatch, including server-only `wakeup.pairing_request`. */
	public static final Set<String> SUPPORTED_KEYS = Set.of(
			"wakeup.generic",
			"wakeup.thinking_of_you",
			"wakeup.new_moment",
			"wakeup.capsule_ready",
			"wakeup.daily_prompt",
			"wakeup.pairing_request");

	private WakeupKeys() {}
}
