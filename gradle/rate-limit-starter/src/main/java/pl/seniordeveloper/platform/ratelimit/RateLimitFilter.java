package pl.seniordeveloper.platform.ratelimit;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.function.LongSupplier;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.core.Ordered;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.server.PathContainer;
import org.springframework.http.server.RequestPath;
import org.springframework.web.filter.OncePerRequestFilter;

/**
 * Filtr limitów żądań. Każda reguła pasująca do metody i ścieżki żądania bierze token z kubełka
 * klienta; pierwsza, której zabraknie tokenów, odrzuca żądanie odpowiedzią 429 z nagłówkiem {@code
 * Retry-After} i ciałem RFC 9457 o stałej, ogólnej treści. Każde odrzucenie to jedna linia WARN z
 * nazwą reguły i skrótem klucza klienta, nigdy z samym adresem IP ani nazwą użytkownika.
 *
 * <p>Ścieżkę parsuje {@link RequestPath} tak jak Spring MVC, więc reguła widzi tę samą ścieżkę,
 * którą routuje kontroler. Limity żyją w pamięci tej instancji aplikacji.
 */
public final class RateLimitFilter extends OncePerRequestFilter implements Ordered {

  private static final Logger LOG = LoggerFactory.getLogger(RateLimitFilter.class);

  static final String PROBLEM =
      "{\"type\":\"about:blank\",\"title\":\"Too Many Requests\",\"status\":429,"
          + "\"detail\":\"Too many requests. Try again later.\"}";

  private final List<RateLimitRule> rules;

  private final int order;

  private final ClientKeyDigest digest = new ClientKeyDigest();

  private RateLimitFilter(List<RateLimitRule> rules, int order) {
    this.rules = rules;
    this.order = order;
  }

  /**
   * Buduje filtr z ustawień; błędna reguła zatrzymuje start aplikacji.
   *
   * @param properties ustawienia {@code platform.rate-limit}
   * @param nanoTime źródło czasu monotonicznego w nanosekundach, w aplikacji {@code
   *     System::nanoTime}
   * @return filtr z regułami w kolejności z konfiguracji
   * @throws IllegalArgumentException gdy reguła nie ma nazwy, ścieżek, dodatniej pojemności albo
   *     okresu, gdy dwie reguły mają tę samą nazwę albo wzorzec ścieżki jest błędny
   */
  public static RateLimitFilter of(PlatformRateLimitProperties properties, LongSupplier nanoTime) {
    List<RateLimitRule> rules =
        properties.rules().stream()
            .map(rule -> RateLimitRule.of(rule, properties.maxKeysPerRule(), nanoTime))
            .toList();
    Set<String> names = new HashSet<>();
    rules.stream()
        .filter(rule -> !names.add(rule.name()))
        .findFirst()
        .ifPresent(rule -> {
          throw new IllegalArgumentException(
              "two rate-limit rules are named '" + rule.name() + "'");
        });
    return new RateLimitFilter(rules, properties.filterOrder());
  }

  @Override
  protected void doFilterInternal(
      HttpServletRequest request, HttpServletResponse response, FilterChain chain)
      throws ServletException, IOException {
    PathContainer path =
        RequestPath.parse(request.getRequestURI(), request.getContextPath())
            .pathWithinApplication();
    for (RateLimitRule rule : rules) {
      if (rule.matches(request.getMethod(), path)) {
        Duration retryAfter = rule.tryConsume(request);
        if (!retryAfter.isZero()) {
          reject(rule, request, response, retryAfter);
          return;
        }
      }
    }
    chain.doFilter(request, response);
  }

  private void reject(
      RateLimitRule rule,
      HttpServletRequest request,
      HttpServletResponse response,
      Duration retryAfter)
      throws IOException {
    long seconds = retryAfterSeconds(retryAfter);
    LOG.warn(
        "Rate limit '{}' rejected client {}; retry after {} s",
        rule.name(),
        digest.digest(rule.key(request)),
        seconds);
    response.setStatus(HttpStatus.TOO_MANY_REQUESTS.value());
    response.setHeader(HttpHeaders.RETRY_AFTER, Long.toString(seconds));
    response.setContentType(MediaType.APPLICATION_PROBLEM_JSON_VALUE);
    response.setCharacterEncoding(StandardCharsets.UTF_8.name());
    response.getWriter().write(PROBLEM);
  }

  /** Pełne sekundy w górę, co najmniej 1: {@code Retry-After} nie zna ułamków. */
  static long retryAfterSeconds(Duration wait) {
    long seconds = wait.toSeconds() + (wait.toNanosPart() > 0 ? 1 : 0);
    return Math.max(1, seconds);
  }

  @Override
  public int getOrder() {
    return order;
  }
}
