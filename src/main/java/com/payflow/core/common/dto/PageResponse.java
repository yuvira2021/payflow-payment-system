package com.payflow.core.common.dto;
import java.util.List; public record PageResponse<T>(List<T> items,int offset,int limit) {}
