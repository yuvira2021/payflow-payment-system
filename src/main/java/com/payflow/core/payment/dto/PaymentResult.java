package com.payflow.core.payment.dto;
public record PaymentResult(int httpStatus,PaymentResponse response,boolean replayed) {}
