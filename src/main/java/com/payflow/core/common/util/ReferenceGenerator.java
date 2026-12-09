package com.payflow.core.common.util;
import java.util.UUID; public final class ReferenceGenerator { private ReferenceGenerator(){} public static String generate(UUID id){return "PF-"+id;} }
