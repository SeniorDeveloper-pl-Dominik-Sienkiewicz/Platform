package pl.seniordeveloper.platform.ratelimit;

import java.time.Duration;
import java.util.List;
import java.util.Set;
import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/**
 * Ustawienia startera limitów żądań. Starter działa dopiero z {@code
 * platform.rate-limit.enabled=true} i nie ma żadnej reguły domyślnej: każdą regułę deklaruje
 * aplikacja.
 *
 * @param enabled turns the rate-limit filter on; off by default, so an application opts in
 * @param filterOrder order of the servlet filter; the default 0 runs after Spring Security (-100),
 *     so the principal key strategy sees the authenticated user
 * @param maxKeysPerRule most clients (keys) one rule keeps a bucket for; the least valuable is
 *     evicted beyond it
 * @param rules the rules, each applied to every request it matches
 */
@ConfigurationProperties(prefix = "platform.rate-limit")
public record PlatformRateLimitProperties(
    @DefaultValue("false") boolean enabled,
    @DefaultValue("0") int filterOrder,
    @DefaultValue("10000") int maxKeysPerRule,
    @DefaultValue List<Rule> rules) {

  /**
   * Jedna reguła: na które żądania działa, ile ich przepuszcza w okresie i po czym rozróżnia
   * klientów.
   *
   * @param name name of the rule in logs, for example {@code auth}
   * @param paths path patterns within the application, in Spring MVC syntax, for example {@code
   *     /api/auth/**}
   * @param methods HTTP methods the rule applies to; empty means every method
   * @param capacity requests one client may make within one refill period
   * @param refillPeriod period in which the capacity refills, gradually
   * @param key what identifies a client: its IP address, or the authenticated principal
   */
  public record Rule(
      String name,
      @DefaultValue List<String> paths,
      @DefaultValue Set<String> methods,
      long capacity,
      Duration refillPeriod,
      @DefaultValue("client-ip") KeyStrategy key) {}

  /** Po czym reguła rozróżnia klientów. */
  public enum KeyStrategy {
    /** The client IP address as the servlet container reports it. */
    CLIENT_IP,
    /** The authenticated principal's name; the client IP address for an anonymous request. */
    PRINCIPAL
  }
}
