package pl.seniordeveloper.platform.observability;

import static io.micrometer.observation.tck.TestObservationRegistryAssert.assertThat;

import io.micrometer.observation.Observation;
import io.micrometer.observation.tck.TestObservationRegistry;
import jakarta.servlet.http.HttpServletResponse;
import org.junit.jupiter.api.Test;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.web.filter.ServerHttpObservationFilter;

class ServerObservationIsolationTest {

  @Test
  void aFailedRequestCannotLeakItsObservationIntoTheNextRequest() throws Exception {
    var registry = TestObservationRegistry.create();
    registry.observationConfig().observationFilter(new ServerErrorSpanStatus());
    var filter = new ServerHttpObservationFilter(registry);
    var parent = Observation.start("parent", registry);
    try (var scope = parent.openScope()) {
      filter.doFilter(
          new MockHttpServletRequest("GET", "/api/one"),
          new MockHttpServletResponse(),
          (request, response) -> ((HttpServletResponse) response).setStatus(503));
      assertThat(registry)
          .hasRemainingCurrentScopeSameAs(scope)
          .hasRemainingCurrentObservationSameAs(parent);
    } finally {
      parent.stop();
    }
    assertThat(registry)
        .hasNumberOfObservationsWithNameEqualTo("http.server.requests", 1)
        .hasAnObservationWithAKeyValue("outcome", "SERVER_ERROR")
        .doesNotHaveAnyRemainingCurrentObservation()
        .doesNotHaveAnyRemainingCurrentScope();
  }
}
