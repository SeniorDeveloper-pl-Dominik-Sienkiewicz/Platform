package pl.seniordeveloper.platform.ratelimit;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Duration;
import java.util.concurrent.atomic.AtomicLong;
import net.jqwik.api.ForAll;
import net.jqwik.api.Property;
import net.jqwik.api.constraints.IntRange;

class RateLimitRefillPropertyTest {

  @Property(tries = 100)
  void aDrainedClientCannotBorrowAnotherClientsTokensOrRefillEarly(
      @ForAll @IntRange(min = 1, max = 100) int capacity,
      @ForAll @IntRange(min = 1, max = 60000) int millisPerToken) {
    var clock = new AtomicLong();
    var interval = Duration.ofMillis(millisPerToken);
    var buckets = new RateLimitBuckets(capacity, interval.multipliedBy(capacity), 2, clock::get);
    for (int i = 0; i < capacity; i++) {
      assertThat(buckets.tryConsume("one")).isZero();
    }
    assertThat(buckets.tryConsume("one")).isEqualTo(interval);
    assertThat(buckets.tryConsume("two")).isZero();
    clock.set(interval.toNanos() - 1);
    assertThat(buckets.tryConsume("one")).isEqualTo(Duration.ofNanos(1));
    clock.incrementAndGet();
    assertThat(buckets.tryConsume("one")).isZero();
    assertThat(buckets.tryConsume("one")).isEqualTo(interval);
  }
}
