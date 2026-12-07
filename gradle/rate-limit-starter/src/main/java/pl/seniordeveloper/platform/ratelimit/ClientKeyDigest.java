package pl.seniordeveloper.platform.ratelimit;

import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.SecureRandom;
import java.util.HexFormat;
import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;

/**
 * Skrót klucza klienta do logów: HMAC-SHA256 z losowym kluczem tej instancji, skrócony do 12
 * znaków. Pozwala połączyć odrzucenia jednego klienta w logach instancji, ale nie odtworzyć adresu
 * IP ani nazwy użytkownika, także słownikiem wszystkich adresów IPv4, bo klucz nie opuszcza
 * pamięci.
 */
final class ClientKeyDigest {

  private static final String ALGORITHM = "HmacSHA256";

  private static final int LENGTH = 12;

  private final SecretKeySpec secret;

  ClientKeyDigest() {
    byte[] key = new byte[32];
    new SecureRandom().nextBytes(key);
    this.secret = new SecretKeySpec(key, ALGORITHM);
  }

  String digest(String clientKey) {
    try {
      Mac mac = Mac.getInstance(ALGORITHM);
      mac.init(secret);
      byte[] hash = mac.doFinal(clientKey.getBytes(StandardCharsets.UTF_8));
      return HexFormat.of().formatHex(hash).substring(0, LENGTH);
    } catch (GeneralSecurityException e) {
      throw new IllegalStateException("HmacSHA256 is unavailable in this JVM", e);
    }
  }
}
