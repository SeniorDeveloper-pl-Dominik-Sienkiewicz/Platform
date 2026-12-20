package pl.seniordeveloper.platform.ratelimit;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Duration;
import java.util.List;
import java.util.Set;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.EnumSource;
import org.springframework.mock.web.MockFilterChain;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;
import pl.seniordeveloper.platform.ratelimit.PlatformRateLimitProperties.KeyStrategy;
import pl.seniordeveloper.platform.ratelimit.PlatformRateLimitProperties.Rule;

final class RateLimitClientIdentityTest {

  @ParameterizedTest
  @EnumSource(KeyStrategy.class)
  void anonymousClientsCannotResetTheirQuotaByChangingForwardingHeaders(KeyStrategy strategy)
      throws Exception {
    final Rule rule =
        new Rule("search", List.of("/search"), Set.of("GET"), 1, Duration.ofMinutes(1), strategy);
    final RateLimitFilter filter =
        RateLimitFilter.of(new PlatformRateLimitProperties(true, 0, 100, List.of(rule)), () -> 0L);

    assertThat(search(filter, "192.0.2.1", "198.51.100.1")).isEqualTo(200);
    assertThat(search(filter, "192.0.2.1", "198.51.100.2")).isEqualTo(429);
    assertThat(search(filter, "192.0.2.2", "198.51.100.1")).isEqualTo(200);
  }

  private static int search(RateLimitFilter filter, String address, String claimedAddress)
      throws Exception {
    final MockHttpServletRequest request = new MockHttpServletRequest("GET", "/search");
    request.setRemoteAddr(address);
    request.addHeader("Forwarded", "for=" + claimedAddress);
    request.addHeader("X-Forwarded-For", claimedAddress);
    request.addHeader("X-Real-IP", claimedAddress);
    final MockHttpServletResponse response = new MockHttpServletResponse();
    final MockFilterChain chain = new MockFilterChain();
    filter.doFilter(request, response, chain);
    assertThat(chain.getRequest() != null).isEqualTo(response.getStatus() == 200);
    return response.getStatus();
  }
}
