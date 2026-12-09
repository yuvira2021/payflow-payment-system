package com.payflow.core.payment.dto;
import java.util.UUID; import jakarta.validation.constraints.*; public record CreatePaymentRequest(@NotNull UUID sourceAccountId,@NotNull UUID destinationAccountId,@Positive long amountMinor,@NotBlank @Pattern(regexp="INR") String currency) {}
