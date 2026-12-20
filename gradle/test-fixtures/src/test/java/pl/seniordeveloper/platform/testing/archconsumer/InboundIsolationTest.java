package pl.seniordeveloper.platform.testing.archconsumer;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import com.tngtech.archunit.core.importer.ClassFileImporter;
import org.junit.jupiter.api.Test;
import pl.seniordeveloper.platform.testing.arch.HexagonalRules;

class InboundIsolationTest {
  private static final String LAYOUT = "pl.seniordeveloper.platform.testing.arch.layout.";

  @Test
  void rejectsDirectPersistenceCallsButAllowsPorts() {
    var rule =
        HexagonalRules.inboundAdaptersDoNotDependOnOutboundAdapters(
            "..adapter.in..", "..adapter.out..");
    var importer = new ClassFileImporter();
    var bypass = importer.importPackages(LAYOUT + "inboundonoutbound");
    assertThat(rule.evaluate(bypass).getFailureReport().toString()).contains("InvoiceTable");
    rule.check(importer.importPackages(LAYOUT + "canon"));
    assertThatThrownBy(() -> rule.check(importer.importPackages(LAYOUT + "canon.domain")))
        .isInstanceOf(AssertionError.class);
  }
}
