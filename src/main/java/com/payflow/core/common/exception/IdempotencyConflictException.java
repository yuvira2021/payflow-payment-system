package com.payflow.core.common.exception;
public class IdempotencyConflictException extends BusinessRejectionException { public IdempotencyConflictException(){super(409,"Idempotency conflict");} }
