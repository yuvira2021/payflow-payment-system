package com.payflow.core.security.principal;
import java.util.UUID; import com.payflow.core.user.domain.UserRole; public record CurrentUser(UUID id,UserRole role) {}
