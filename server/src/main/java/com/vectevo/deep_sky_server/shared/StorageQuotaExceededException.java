package com.vectevo.deep_sky_server.shared;

/**
 * Thrown when an upload exceeds single-envelope/blob or per-couple storage quotas (`CA-08`, `ADR-0014`).
 */
public class StorageQuotaExceededException extends RuntimeException {

	private final String errorCode;
	private final int httpStatus;

	public StorageQuotaExceededException(String errorCode, String message) {
		this(
				errorCode,
				message,
				"COUPLE_STORAGE_QUOTA_EXCEEDED".equals(errorCode) ? 507 : 413);
	}

	public StorageQuotaExceededException(String errorCode, String message, int httpStatus) {
		super(message);
		this.errorCode = errorCode;
		this.httpStatus = httpStatus;
	}

	public String getErrorCode() {
		return errorCode;
	}

	public int getHttpStatus() {
		return httpStatus;
	}
}
