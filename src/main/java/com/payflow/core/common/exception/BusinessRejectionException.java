package com.payflow.core.common.exception;
public class BusinessRejectionException extends RuntimeException { public final int status; public BusinessRejectionException(int status,String message){super(message);this.status=status;} }
