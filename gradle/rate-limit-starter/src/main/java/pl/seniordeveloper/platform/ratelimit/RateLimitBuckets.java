package pl.seniordeveloper.platform.ratelimit;

import com.github.benmanes.caffeine.cache.Cache;
import com.github.benmanes.caffeine.cache.Caffeine;
import io.github.bucket4j.Bandwidth;
import io.github.bucket4j.Bucket;
import io.github.bucket4j.ConsumptionProbe;
import io.github.bucket4j.TimeMeter;
import java.time.Duration;
import java.util.function.LongSupplier;

/**
 * Kubełki tokenów jednej reguły, po jednym na klienta, w pamięci tej instancji aplikacji. Pamięć
 * jest ograniczona: najwyżej {@code maxKeys} kubełków, a kubełek nieużywany przez okres
 * uzupełnienia wypada, bo po tym czasie i tak byłby pełny, więc wyrzucenie niczego nie zmienia.
 * Klient wyrzucony przez limit rozmiaru zaczyna od pełnego kubełka.
 */
final class RateLimitBuckets {

  private final Cache<String, Bucket> buckets;

  private final Bandwidth limit;

  private final TimeMeter time;

  RateLimitBuckets(long capacity, Duration refillPeriod, int maxKeys, LongSupplier nanoTime) {
    this.limit =
        Bandwidth.builder().capacity(capacity).refillGreedy(capacity, refillPeriod).build();
    this.time = new NanoTimeMeter(nanoTime);
    this.buckets =
        Caffeine.newBuilder()
            .maximumSize(maxKeys)
            .expireAfterAccess(refillPeriod)
            .ticker(nanoTime::getAsLong)
            .build();
  }

  /**
   * Bierze jeden token z kubełka klienta.
   *
   * @return {@link Duration#ZERO}, gdy żądanie przechodzi, inaczej czas do następnego tokenu
   */
  Duration tryConsume(String key) {
    Bucket bucket = buckets.get(key, ignored -> newBucket());
    ConsumptionProbe probe = bucket.tryConsumeAndReturnRemaining(1);
    return probe.isConsumed() ? Duration.ZERO : Duration.ofNanos(probe.getNanosToWaitForRefill());
  }

  /** Liczba kubełków po zaległym sprzątaniu pamięci podręcznej. */
  long size() {
    buckets.cleanUp();
    return buckets.estimatedSize();
  }

  private Bucket newBucket() {
    return Bucket.builder().addLimit(limit).withCustomTimePrecision(time).build();
  }

  private record NanoTimeMeter(LongSupplier nanoTime) implements TimeMeter {

    @Override
    public long currentTimeNanos() {
      return nanoTime.getAsLong();
    }

    @Override
    public boolean isWallClockBased() {
      return false;
    }
  }
}
