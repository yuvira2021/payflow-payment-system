package com.payflow.core.common.exception;
public record ApiError(int status,String message,String traceId) {}
