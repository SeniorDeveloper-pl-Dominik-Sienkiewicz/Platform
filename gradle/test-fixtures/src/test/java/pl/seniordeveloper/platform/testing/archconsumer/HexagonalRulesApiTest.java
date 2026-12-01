package pl.seniordeveloper.platform.testing.archconsumer;

import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;

import org.junit.jupiter.api.Test;
import pl.seniordeveloper.platform.testing.arch.HexagonalRules;

class HexagonalRulesApiTest {

  @Test
  void consumersCanSelectIndividualHexagonalRules() {
    assertDoesNotThrow(() -> {
      HexagonalRules.class.getMethod("domainIsFreeOfFrameworks", String.class);
      HexagonalRules.class.getMethod(
          "domainDependsOnNothingOutsideItself", String.class, String.class, String.class);
      HexagonalRules.class.getMethod(
          "applicationReachesAdaptersThroughPorts", String.class, String.class);
    });
  }
}
