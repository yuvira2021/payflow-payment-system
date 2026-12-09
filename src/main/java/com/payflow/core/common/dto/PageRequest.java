package com.payflow.core.common.dto;
public record PageRequest(int offset,int limit){public PageRequest{if(offset<0||limit<1||limit>100)throw new IllegalArgumentException();}}
