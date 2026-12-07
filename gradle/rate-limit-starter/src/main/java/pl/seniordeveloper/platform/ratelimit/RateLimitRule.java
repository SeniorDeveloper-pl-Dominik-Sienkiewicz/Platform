package pl.seniordeveloper.platform.ratelimit;

import jakarta.servlet.http.HttpServletRequest;
import java.security.Principal;
import java.time.Duration;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.function.LongSupplier;
import java.util.stream.Collectors;
import org.springframework.http.server.PathContainer;
import org.springframework.web.util.pattern.PathPattern;
import org.springframework.web.util.pattern.PathPatternParser;
import pl.seniordeveloper.platform.ratelimit.PlatformRateLimitProperties.KeyStrategy;
import pl.seniordeveloper.platform.ratelimit.PlatformRateLimitProperties.Rule;

/**
 * Reguła z konfiguracji, sprawdzona przy starcie: wzorce ścieżek sparsowane jak w Spring MVC
 * ({@link PathPatternParser}), metody wielkimi literami i własne kubełki klientów. Błędna reguła
 * zatrzymuje start aplikacji, zamiast po cichu niczego nie limitować.
 */
final class RateLimitRule {

  private final String name;

  private final List<PathPattern> paths;

  private final Set<String> methods;

  private final KeyStrategy keyStrategy;

  private final RateLimitBuckets buckets;

  private RateLimitRule(
      String name,
      List<PathPattern> paths,
      Set<String> methods,
      KeyStrategy keyStrategy,
      RateLimitBuckets buckets) {
    this.name = name;
    this.paths = paths;
    this.methods = methods;
    this.keyStrategy = keyStrategy;
    this.buckets = buckets;
  }

  static RateLimitRule of(Rule rule, int maxKeys, LongSupplier nanoTime) {
    String name = rule.name();
    require(name != null && !name.isBlank(), "a rate-limit rule needs a name");
    require(!rule.paths().isEmpty(), "rate-limit rule '" + name + "' needs at least one path");
    require(rule.capacity() > 0, "rate-limit rule '" + name + "' needs a capacity above 0");
    Duration refillPeriod = rule.refillPeriod();
    require(
        refillPeriod != null && refillPeriod.isPositive(),
        "rate-limit rule '" + name + "' needs a positive refill-period");
    require(maxKeys > 0, "platform.rate-limit.max-keys-per-rule must be above 0");
    List<PathPattern> paths =
        rule.paths().stream().map(PathPatternParser.defaultInstance::parse).toList();
    Set<String> methods =
        rule.methods().stream()
            .map(method -> method.trim().toUpperCase(Locale.ROOT))
            .collect(Collectors.toUnmodifiableSet());
    return new RateLimitRule(
        name,
        paths,
        methods,
        rule.key(),
        new RateLimitBuckets(rule.capacity(), refillPeriod, maxKeys, nanoTime));
  }

  String name() {
    return name;
  }

  boolean matches(String method, PathContainer path) {
    return (methods.isEmpty() || methods.contains(method))
        && paths.stream().anyMatch(pattern -> pattern.matches(path));
  }

  /**
   * Bierze token z kubełka klienta żądania.
   *
   * @return {@link Duration#ZERO}, gdy żądanie przechodzi, inaczej czas do następnego tokenu
   */
  Duration tryConsume(HttpServletRequest request) {
    return buckets.tryConsume(key(request));
  }

  String key(HttpServletRequest request) {
    if (keyStrategy == KeyStrategy.PRINCIPAL) {
      Principal principal = request.getUserPrincipal();
      if (principal != null) {
        return "principal:" + principal.getName();
      }
    }
    return "ip:" + request.getRemoteAddr();
  }

  private static void require(boolean condition, String message) {
    if (!condition) {
      throw new IllegalArgumentException(message);
    }
  }
}
