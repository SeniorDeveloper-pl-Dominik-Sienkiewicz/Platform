package pl.seniordeveloper.platform.ratelimit;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatIllegalArgumentException;

import java.time.Duration;
import java.util.List;
import java.util.Set;
import java.util.concurrent.atomic.AtomicLong;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.mock.web.MockFilterChain;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;
import pl.seniordeveloper.platform.ratelimit.PlatformRateLimitProperties.KeyStrategy;
import pl.seniordeveloper.platform.ratelimit.PlatformRateLimitProperties.Rule;

/**
 * Filtr na żądaniach servletowych: które żądania liczy reguła, co dostaje klient ponad limit, po
 * czym reguła rozróżnia klientów i co trafia do logu. Czas płynie tylko z {@link #clock}.
 */
@ExtendWith(OutputCaptureExtension.class)
class RateLimitFilterTest {

  private static final Duration MINUTE = Duration.ofMinutes(1);

  private final AtomicLong clock = new AtomicLong();

  @Test
  void requestsWithinTheCapacityPassAndTheNextOneGets429WithRetryAfterAndAProblemBody()
      throws Exception {
    RateLimitFilter filter =
        filter(rule("auth", List.of("/api/auth/**"), 5, KeyStrategy.CLIENT_IP));

    for (int i = 0; i < 5; i++) {
      assertThat(send(filter, post("/api/auth/login", "203.0.113.7")).passed).isTrue();
    }
    Sent rejected = send(filter, post("/api/auth/login", "203.0.113.7"));

    assertThat(rejected.passed).isFalse();
    assertThat(rejected.response.getStatus()).isEqualTo(429);
    assertThat(rejected.response.getHeader("Retry-After")).isEqualTo("12");
    assertThat(rejected.response.getContentType()).startsWith("application/problem+json");
    assertThat(rejected.response.getContentAsString())
        .isEqualTo(
            "{\"type\":\"about:blank\",\"title\":\"Too Many Requests\",\"status\":429,"
                + "\"detail\":\"Too many requests. Try again later.\"}");
  }

  @Test
  void aRejectedClientPassesAgainOnceTheRetryAfterHasElapsed() throws Exception {
    RateLimitFilter filter =
        filter(rule("auth", List.of("/api/auth/**"), 1, KeyStrategy.CLIENT_IP));
    send(filter, post("/api/auth/login", "203.0.113.7"));
    assertThat(send(filter, post("/api/auth/login", "203.0.113.7")).passed).isFalse();

    clock.addAndGet(MINUTE.toNanos());

    assertThat(send(filter, post("/api/auth/login", "203.0.113.7")).passed).isTrue();
  }

  @Test
  void aRequestOutsideTheRulePathsOrMethodsPassesAndTakesNoToken() throws Exception {
    Rule onlyPost =
        new Rule("llm", List.of("/api/chat"), Set.of("post"), 1, MINUTE, KeyStrategy.CLIENT_IP);
    RateLimitFilter filter = filter(onlyPost);

    assertThat(send(filter, get("/api/chat", "203.0.113.7")).passed).isTrue();
    assertThat(send(filter, post("/api/chat/history", "203.0.113.7")).passed).isTrue();
    assertThat(send(filter, post("/api/other", "203.0.113.7")).passed).isTrue();
    assertThat(send(filter, post("/api/chat", "203.0.113.7")).passed).isTrue();
    assertThat(send(filter, post("/api/chat", "203.0.113.7")).passed).isFalse();
  }

  @Test
  void theClientIpStrategyGivesEachAddressItsOwnBucket() throws Exception {
    RateLimitFilter filter = filter(rule("auth", List.of("/login"), 1, KeyStrategy.CLIENT_IP));

    assertThat(send(filter, post("/login", "203.0.113.7")).passed).isTrue();
    assertThat(send(filter, post("/login", "203.0.113.8")).passed).isTrue();
    assertThat(send(filter, post("/login", "203.0.113.7")).passed).isFalse();
  }

  @Test
  void thePrincipalStrategyFollowsTheUserAcrossAddressesAndSeparatesUsersOnOneAddress()
      throws Exception {
    RateLimitFilter filter = filter(rule("llm", List.of("/api/chat"), 1, KeyStrategy.PRINCIPAL));

    assertThat(send(filter, as("alice", post("/api/chat", "203.0.113.7"))).passed).isTrue();
    assertThat(send(filter, as("bob", post("/api/chat", "203.0.113.7"))).passed).isTrue();
    assertThat(send(filter, as("alice", post("/api/chat", "198.51.100.1"))).passed).isFalse();
  }

  @Test
  void thePrincipalStrategyFallsBackToTheClientIpForAnAnonymousRequest() throws Exception {
    RateLimitFilter filter = filter(rule("llm", List.of("/api/chat"), 1, KeyStrategy.PRINCIPAL));

    assertThat(send(filter, post("/api/chat", "203.0.113.7")).passed).isTrue();
    assertThat(send(filter, post("/api/chat", "203.0.113.8")).passed).isTrue();
    assertThat(send(filter, post("/api/chat", "203.0.113.7")).passed).isFalse();
  }

  @Test
  void everyMatchingRuleAppliesSoAPerAccountAndAPerClientLimitCombine() throws Exception {
    RateLimitFilter filter =
        filter(
            rule("per-client", List.of("/api/chat"), 2, KeyStrategy.CLIENT_IP),
            rule("per-account", List.of("/api/**"), 1, KeyStrategy.PRINCIPAL));

    assertThat(send(filter, as("alice", post("/api/chat", "203.0.113.7"))).passed).isTrue();
    assertThat(send(filter, as("alice", post("/api/chat", "198.51.100.1"))).passed).isFalse();
    assertThat(send(filter, as("bob", post("/api/chat", "203.0.113.7"))).passed).isTrue();
    assertThat(send(filter, as("carol", post("/api/chat", "203.0.113.7"))).passed).isFalse();
  }

  @Test
  void aPathUnderTheContextPathIsMatchedWithinTheApplication() throws Exception {
    RateLimitFilter filter = filter(rule("auth", List.of("/login"), 1, KeyStrategy.CLIENT_IP));
    MockHttpServletRequest first = post("/app/login", "203.0.113.7");
    first.setContextPath("/app");
    MockHttpServletRequest second = post("/app/login", "203.0.113.7");
    second.setContextPath("/app");

    assertThat(send(filter, first).passed).isTrue();
    assertThat(send(filter, second).passed).isFalse();
  }

  @Test
  void eachRejectionLogsOneWarningWithTheRuleNameAndADigestInsteadOfTheAddress(
      CapturedOutput output) throws Exception {
    RateLimitFilter filter = filter(rule("auth", List.of("/login"), 1, KeyStrategy.PRINCIPAL));
    send(filter, as("alice@example.com", post("/login", "203.0.113.7")));
    send(filter, as("alice@example.com", post("/login", "203.0.113.7")));
    send(filter, as("alice@example.com", post("/login", "203.0.113.7")));

    List<String> warnings =
        output.getOut().lines().filter(line -> line.contains("Rate limit")).toList();
    assertThat(warnings)
        .hasSize(2)
        .allSatisfy(line ->
            assertThat(line)
                .contains("WARN", "Rate limit 'auth' rejected client ", "retry after 60 s")
                .doesNotContain("alice", "203.0.113.7"));
    assertThat(warnings.get(0).replaceAll(".*client ([0-9a-f]{12});.*", "$1"))
        .matches("[0-9a-f]{12}")
        .isEqualTo(warnings.get(1).replaceAll(".*client ([0-9a-f]{12});.*", "$1"));
  }

  @Test
  void aRuleWithoutPathsCapacityOrRefillPeriodOrADuplicateNameStopsTheStart() {
    assertThatIllegalArgumentException()
        .isThrownBy(() -> filter(rule("auth", List.of(), 1, KeyStrategy.CLIENT_IP)))
        .withMessageContaining("'auth' needs at least one path");
    assertThatIllegalArgumentException()
        .isThrownBy(() -> filter(rule("auth", List.of("/login"), 0, KeyStrategy.CLIENT_IP)))
        .withMessageContaining("'auth' needs a capacity above 0");
    assertThatIllegalArgumentException()
        .isThrownBy(() ->
            filter(
                new Rule(
                    "auth", List.of("/login"), Set.of(), 1, Duration.ZERO, KeyStrategy.CLIENT_IP)))
        .withMessageContaining("'auth' needs a positive refill-period");
    assertThatIllegalArgumentException()
        .isThrownBy(() ->
            filter(
                rule("auth", List.of("/login"), 1, KeyStrategy.CLIENT_IP),
                rule("auth", List.of("/register"), 1, KeyStrategy.CLIENT_IP)))
        .withMessageContaining("two rate-limit rules are named 'auth'");
  }

  @Test
  void retryAfterRoundsUpToWholeSecondsAndIsAtLeastOne() {
    assertThat(RateLimitFilter.retryAfterSeconds(Duration.ofNanos(1))).isEqualTo(1);
    assertThat(RateLimitFilter.retryAfterSeconds(Duration.ofMillis(12_001))).isEqualTo(13);
    assertThat(RateLimitFilter.retryAfterSeconds(Duration.ofSeconds(12))).isEqualTo(12);
  }

  private RateLimitFilter filter(Rule... rules) {
    return RateLimitFilter.of(
        new PlatformRateLimitProperties(true, 0, 10_000, List.of(rules)), clock::get);
  }

  private static Rule rule(String name, List<String> paths, long capacity, KeyStrategy key) {
    return new Rule(name, paths, Set.of(), capacity, MINUTE, key);
  }

  private static MockHttpServletRequest post(String uri, String address) {
    return request("POST", uri, address);
  }

  private static MockHttpServletRequest get(String uri, String address) {
    return request("GET", uri, address);
  }

  private static MockHttpServletRequest request(String method, String uri, String address) {
    MockHttpServletRequest request = new MockHttpServletRequest(method, uri);
    request.setRemoteAddr(address);
    return request;
  }

  private static MockHttpServletRequest as(String user, MockHttpServletRequest request) {
    request.setUserPrincipal(() -> user);
    return request;
  }

  private static Sent send(RateLimitFilter filter, MockHttpServletRequest request)
      throws Exception {
    MockHttpServletResponse response = new MockHttpServletResponse();
    MockFilterChain chain = new MockFilterChain();
    filter.doFilter(request, response, chain);
    return new Sent(chain.getRequest() != null, response);
  }

  private record Sent(boolean passed, MockHttpServletResponse response) {}
}
