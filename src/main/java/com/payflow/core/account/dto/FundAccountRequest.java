package com.payflow.core.account.dto;
import jakarta.validation.constraints.*; public record FundAccountRequest(@Positive long amountMinor,@NotBlank @Pattern(regexp="INR") String currency) {}
