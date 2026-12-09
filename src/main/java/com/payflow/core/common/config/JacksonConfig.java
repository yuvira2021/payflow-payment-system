package com.payflow.core.common.config;
import org.springframework.context.annotation.*; import org.springframework.boot.autoconfigure.jackson.Jackson2ObjectMapperBuilderCustomizer; @Configuration public class JacksonConfig { @Bean Jackson2ObjectMapperBuilderCustomizer strict(){return b->b.failOnUnknownProperties(true);} }
