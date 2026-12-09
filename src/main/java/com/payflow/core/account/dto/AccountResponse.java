package com.payflow.core.account.dto;
import java.util.UUID; import com.payflow.core.account.domain.Account; public record AccountResponse(UUID id,String accountNumber,String currency,long balanceMinor,String status){public static AccountResponse from(Account a){return new AccountResponse(a.id(),a.accountNumber(),a.currency(),a.balanceMinor(),a.status().name());}}
