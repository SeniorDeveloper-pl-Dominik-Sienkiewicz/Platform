package example.migrate;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.SQLException;
import java.util.Objects;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;
import org.testcontainers.postgresql.PostgreSQLContainer;
import org.testcontainers.utility.DockerImageName;
import pl.seniordeveloper.platform.testing.PlatformImages;

public abstract class MigrationCompatibility {
  protected abstract boolean accepts(Connection connection) throws SQLException;

  @Test
  @Tag("integration")
  final void previousBackendRemainsCompatible() throws IOException, SQLException {
    verify(
        Path.of("previous"),
        Path.of("../src/main/resources/db/migration"),
        Files.readString(Path.of("schema")).strip(),
        this::accepts);
  }

  @FunctionalInterface
  interface Contract {
    boolean accepts(Connection connection) throws SQLException;
  }

  static void verify(Path installed, Path candidate, String schema, Contract contract)
      throws IOException, SQLException {
    Objects.requireNonNull(contract, "A previous backend contract is required");
    PostgresMigration.validate(schema, installed);
    PostgresMigration.validate(schema, candidate);
    var image =
        DockerImageName.parse(PlatformImages.PGVECTOR).asCompatibleSubstituteFor("postgres");
    try (var database = new PostgreSQLContainer(image).withReuse(false)) {
      database.start();
      apply(installed, schema, database);
      check(contract, database, schema, "before");
      apply(candidate, schema, database);
      check(contract, database, schema, "after");
    }
  }

  private static void apply(Path sql, String schema, PostgreSQLContainer database)
      throws IOException {
    int count =
        PostgresMigration.migrate(
            sql, schema, database.getJdbcUrl(), database.getUsername(), database.getPassword());
    if (count == 0) {
      throw new AssertionError("Expected at least one migration in each upgrade step");
    }
  }

  private static void check(
      Contract contract, PostgreSQLContainer database, String schema, String phase)
      throws SQLException {
    try (Connection connection = database.createConnection("")) {
      connection.setSchema(schema);
      if (!schema.equals(connection.getSchema()) || !contract.accepts(connection)) {
        throw new AssertionError("Previous backend contract failed " + phase + " upgrade");
      }
    }
  }
}
