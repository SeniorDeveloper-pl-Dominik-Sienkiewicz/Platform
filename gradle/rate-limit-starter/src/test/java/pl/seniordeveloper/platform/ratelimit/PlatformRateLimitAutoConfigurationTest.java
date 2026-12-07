package pl.seniordeveloper.platform.ratelimit;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.stream.Stream;
import org.junit.jupiter.api.Test;
import org.springframework.boot.autoconfigure.AutoConfiguration;
import org.springframework.boot.autoconfigure.AutoConfigurations;
import org.springframework.boot.context.annotation.ImportCandidates;
import org.springframework.boot.test.context.runner.ApplicationContextRunner;
import org.springframework.boot.test.context.runner.WebApplicationContextRunner;
import org.springframework.mock.web.MockFilterChain;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.util.ClassUtils;

/**
 * Starter tak, jak widzi go aplikacja: auto-konfiguracja z {@code AutoConfiguration.imports},
 * reguły z właściwości {@code platform.rate-limit.*}. Bez {@code enabled=true} filtra nie ma.
 */
class PlatformRateLimitAutoConfigurationTest {

  private final WebApplicationContextRunner web =
      new WebApplicationContextRunner()
          .withConfiguration(AutoConfigurations.of(starterAutoConfigurations()));

  @Test
  void withoutEnabledTheStarterRegistersNoFilterEvenWithRules() {
    web.withPropertyValues(
            "platform.rate-limit.rules[0].name=auth",
            "platform.rate-limit.rules[0].paths=/login",
            "platform.rate-limit.rules[0].capacity=1",
            "platform.rate-limit.rules[0].refill-period=1m")
        .run(context -> assertThat(context).hasNotFailed().doesNotHaveBean(RateLimitFilter.class));
  }

  @Test
  void enabledRulesBindFromPropertiesAndLimitRequests() {
    web.withPropertyValues(
            "platform.rate-limit.enabled=true",
            "platform.rate-limit.filter-order=-101",
            "platform.rate-limit.rules[0].name=auth",
            "platform.rate-limit.rules[0].paths=/api/auth/**",
            "platform.rate-limit.rules[0].methods=POST",
            "platform.rate-limit.rules[0].capacity=1",
            "platform.rate-limit.rules[0].refill-period=1m",
            "platform.rate-limit.rules[0].key=principal")
        .run(context -> {
          RateLimitFilter filter = context.getBean(RateLimitFilter.class);
          assertThat(filter.getOrder()).isEqualTo(-101);
          assertThat(status(filter, "POST")).isEqualTo(200);
          assertThat(status(filter, "GET")).isEqualTo(200);
          assertThat(status(filter, "POST")).isEqualTo(429);
        });
  }

  @Test
  void anInvalidRuleFailsTheStart() {
    web.withPropertyValues(
            "platform.rate-limit.enabled=true",
            "platform.rate-limit.rules[0].name=auth",
            "platform.rate-limit.rules[0].paths=/login",
            "platform.rate-limit.rules[0].capacity=0",
            "platform.rate-limit.rules[0].refill-period=1m")
        .run(context ->
            assertThat(context)
                .getFailure()
                .rootCause()
                .hasMessageContaining("'auth' needs a capacity above 0"));
  }

  @Test
  void aNonWebApplicationGetsNoFilter() {
    new ApplicationContextRunner()
        .withConfiguration(AutoConfigurations.of(starterAutoConfigurations()))
        .withPropertyValues("platform.rate-limit.enabled=true")
        .run(context -> assertThat(context).doesNotHaveBean(RateLimitFilter.class));
  }

  private static int status(RateLimitFilter filter, String method) throws Exception {
    MockHttpServletRequest request = new MockHttpServletRequest(method, "/api/auth/login");
    request.setRemoteAddr("203.0.113.7");
    MockHttpServletResponse response = new MockHttpServletResponse();
    filter.doFilter(request, response, new MockFilterChain());
    return response.getStatus();
  }

  private static Class<?>[] starterAutoConfigurations() {
    ClassLoader loader = PlatformRateLimitAutoConfigurationTest.class.getClassLoader();
    String prefix = PlatformRateLimitAutoConfigurationTest.class.getPackageName() + ".";
    Stream<Class<?>> starter =
        ImportCandidates.load(AutoConfiguration.class, loader).getCandidates().stream()
            .filter(name -> name.startsWith(prefix))
            .map(name -> ClassUtils.resolveClassName(name, loader));
    return starter.toArray(Class<?>[]::new);
  }
}
