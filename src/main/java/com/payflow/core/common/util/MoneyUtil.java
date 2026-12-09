package com.payflow.core.common.util;
public final class MoneyUtil { private MoneyUtil(){} public static long add(long a,long b){return Math.addExact(a,b);} public static void positive(long n){if(n<=0)throw new IllegalArgumentException("Positive amount required");} }
