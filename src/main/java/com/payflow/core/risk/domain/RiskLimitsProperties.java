package com.payflow.core.risk.domain;
public record RiskLimitsProperties(long transactionLimit,long dailyLimit,int velocityLimit) {}
