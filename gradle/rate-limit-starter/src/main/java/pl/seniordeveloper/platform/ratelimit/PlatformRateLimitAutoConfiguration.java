package pl.seniordeveloper.platform.ratelimit;

import org.springframework.boot.autoconfigure.AutoConfiguration;
import org.springframework.boot.autoconfigure.condition.ConditionalOnBooleanProperty;
import org.springframework.boot.autoconfigure.condition.ConditionalOnClass;
import org.springframework.boot.autoconfigure.condition.ConditionalOnWebApplication;
import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.context.annotation.Bean;
import org.springframework.web.filter.OncePerRequestFilter;

/**
 * Rejestruje {@link RateLimitFilter} w aplikacji servletowej, tylko gdy aplikacja włączy {@code
 * platform.rate-limit.enabled}: starter na classpath bez tej właściwości niczego nie zmienia.
 * Spring Boot rejestruje bean filtra w kontenerze servletów w kolejności z {@code
 * platform.rate-limit.filter-order}.
 */
@AutoConfiguration
@ConditionalOnWebApplication(type = ConditionalOnWebApplication.Type.SERVLET)
@ConditionalOnClass(OncePerRequestFilter.class)
@ConditionalOnBooleanProperty("platform.rate-limit.enabled")
@EnableConfigurationProperties(PlatformRateLimitProperties.class)
public class PlatformRateLimitAutoConfiguration {

  /** Tworzona przez Spring Boota z {@code AutoConfiguration.imports}. */
  public PlatformRateLimitAutoConfiguration() {}

  @Bean
  RateLimitFilter platformRateLimitFilter(PlatformRateLimitProperties properties) {
    return RateLimitFilter.of(properties, System::nanoTime);
  }
}
