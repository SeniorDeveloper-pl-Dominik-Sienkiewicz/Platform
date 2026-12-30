package example.migrate;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.SQLException;
import java.util.ArrayList;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import pl.seniordeveloper.platform.testing.IntegrationTest;

@IntegrationTest
class MigrationCompatibilityIT {

  @TempDir Path root;

  @Test
  void oldBackendCanReadAndWriteAcrossAnAdditiveUpgrade() throws Exception {
    var counts = new ArrayList<Integer>();
    MigrationCompatibility.verify(
        installed(),
        candidate("ALTER TABLE ops.sample ADD COLUMN note text;"),
        "ops",
        connection -> {
          assertThat(connection.getSchema()).isEqualTo("ops");
          counts.add(writeAndCount(connection));
          return true;
        });
    assertThat(counts).containsExactly(1, 2);
  }

  @Test
  void aNewRequiredColumnBreaksTheOldWriter() throws IOException {
    var previous = installed();
    var next = candidate("ALTER TABLE ops.sample ADD COLUMN note text NOT NULL;");
    assertThatThrownBy(() ->
            MigrationCompatibility.verify(
                previous,
                next,
                "ops",
                connection -> {
                  connection.setAutoCommit(false);
                  try (var statement = connection.createStatement()) {
                    statement.executeUpdate("INSERT INTO ops.sample DEFAULT VALUES");
                    connection.rollback();
                    return true;
                  }
                }))
        .isInstanceOf(SQLException.class)
        .extracting(error -> ((SQLException) error).getSQLState())
        .isEqualTo("23502");
  }

  @Test
  void aBrokenBaselineCannotBeMistakenForASuccessfulUpgrade() throws IOException {
    var previous = installed();
    var next = candidate("ALTER TABLE ops.sample ADD COLUMN note text;");
    assertThatThrownBy(
            () -> MigrationCompatibility.verify(previous, next, "ops", connection -> false))
        .isInstanceOf(AssertionError.class)
        .hasMessageContaining("before");
  }

  private static int writeAndCount(Connection connection) throws SQLException {
    try (var statement = connection.createStatement()) {
      statement.executeUpdate("INSERT INTO ops.sample DEFAULT VALUES");
      try (var result = statement.executeQuery("SELECT count(*) FROM ops.sample")) {
        result.next();
        return result.getInt(1);
      }
    }
  }

  private Path installed() throws IOException {
    Path previous = Files.createDirectory(root.resolve("previous"));
    Files.writeString(
        previous.resolve("V1__sample.sql"), "CREATE TABLE ops.sample (id serial PRIMARY KEY);");
    return previous;
  }

  private Path candidate(String addition) throws IOException {
    Path next = Files.createDirectory(root.resolve("next"));
    Files.copy(root.resolve("previous/V1__sample.sql"), next.resolve("V1__sample.sql"));
    Files.writeString(next.resolve("V2__note.sql"), addition);
    return next;
  }
}
