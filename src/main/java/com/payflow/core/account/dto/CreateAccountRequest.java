package com.payflow.core.account.dto;
import jakarta.validation.constraints.*; public record CreateAccountRequest(@NotBlank @Pattern(regexp="INR") String currency) {}
