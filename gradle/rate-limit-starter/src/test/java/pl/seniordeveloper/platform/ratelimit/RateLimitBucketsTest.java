package pl.seniordeveloper.platform.ratelimit;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Duration;
import java.util.concurrent.atomic.AtomicLong;
import org.junit.jupiter.api.Test;

/** Pamięć kubełków jest ograniczona liczbą kluczy i wygasa po bezczynnym okresie uzupełnienia. */
class RateLimitBucketsTest {

  private final AtomicLong clock = new AtomicLong();

  @Test
  void manyClientsNeverHoldMoreBucketsThanTheKeyLimit() {
    RateLimitBuckets buckets = new RateLimitBuckets(5, Duration.ofMinutes(1), 100, clock::get);

    for (int client = 0; client < 10_000; client++) {
      buckets.tryConsume("ip:10.0." + (client / 256) + "." + (client % 256));
    }

    assertThat(buckets.size()).isLessThanOrEqualTo(100);
  }

  @Test
  void aBucketIdleForTheWholeRefillPeriodIsDropped() {
    RateLimitBuckets buckets = new RateLimitBuckets(5, Duration.ofMinutes(1), 100, clock::get);
    buckets.tryConsume("ip:203.0.113.7");

    clock.addAndGet(Duration.ofMinutes(1).toNanos());

    assertThat(buckets.size()).isZero();
  }
}
