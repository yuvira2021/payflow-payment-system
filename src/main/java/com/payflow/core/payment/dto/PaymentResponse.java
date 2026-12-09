package com.payflow.core.payment.dto;
import java.util.UUID; public record PaymentResponse(UUID paymentId,String status,long amountMinor,String currency,String message) {}
