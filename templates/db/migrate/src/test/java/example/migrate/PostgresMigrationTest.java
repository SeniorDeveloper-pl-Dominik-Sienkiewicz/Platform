package example.migrate;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatIllegalArgumentException;
import static org.junit.jupiter.api.Assumptions.assumeTrue;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.NullAndEmptySource;
import org.junit.jupiter.params.provider.ValueSource;

class PostgresMigrationTest {

  @TempDir Path sql;

  @ParameterizedTest
  @NullAndEmptySource
  @ValueSource(
      strings = {" ", "a,b", "ops;DROP", "pg_catalog", "information_schema", "1abc", "aa\nbb"})
  void refusesAmbiguousOrReservedSchemas(String schema) throws IOException {
    migration();
    assertThatIllegalArgumentException().isThrownBy(() -> PostgresMigration.validate(schema, sql));
  }

  @Test
  void rejectsNamesPostgresWouldTruncate() throws IOException {
    migration();
    PostgresMigration.validate("a", sql);
    PostgresMigration.validate("a".repeat(63), sql);
    assertThatIllegalArgumentException()
        .isThrownBy(() -> PostgresMigration.validate("a".repeat(64), sql));
  }

  @Test
  void rejectsMissingOrEmptyMigrationTreesBeforeOpeningADatabase() throws IOException {
    assertThatIllegalArgumentException()
        .isThrownBy(() -> PostgresMigration.validate("ops", sql.resolve("absent")));
    Files.writeString(sql.resolve("readme.txt"), "not a migration");
    assertThatIllegalArgumentException().isThrownBy(() -> PostgresMigration.validate("ops", sql));
  }

  @Test
  void rejectsMissingCredentialsAndUrlsWithEmbeddedSecrets() {
    assertThatIllegalArgumentException().isThrownBy(() -> PostgresMigration.required(" "));
    assertThatIllegalArgumentException().isThrownBy(() -> PostgresMigration.required(null));
    assertThatIllegalArgumentException()
        .isThrownBy(() -> PostgresMigration.databaseUrl("jdbc:postgresql://db/app?password=marker"))
        .withMessageNotContaining("marker");
    assertThatIllegalArgumentException()
        .isThrownBy(() -> PostgresMigration.databaseUrl("jdbc:postgresql://user:marker@db/app"))
        .withMessageNotContaining("marker");
    assertThat(PostgresMigration.databaseUrl("jdbc:postgresql://db:5432/app"))
        .isEqualTo("jdbc:postgresql://db:5432/app");
  }

  @ParameterizedTest
  @ValueSource(
      strings = {
        "B2__baseline.sql",
        "beforeMigrate.sql",
        "afterMigrate.sql",
        "bad.sql",
        "V1__other.sql",
        "V01__duplicate.sql"
      })
  void rejectsHiddenBaselinesCallbacksAndDuplicateVersions(String file) throws IOException {
    migration();
    Files.writeString(sql.resolve(file), "SELECT 2;");
    assertThatIllegalArgumentException().isThrownBy(() -> PostgresMigration.validate("ops", sql));
  }

  @Test
  void rejectsLinksEvenWhenValidMigrationsExist() throws IOException {
    migration();
    Files.createSymbolicLink(sql.resolve("V2__external.sql"), sql.resolve("nested/V1__init.sql"));
    assertThatIllegalArgumentException().isThrownBy(() -> PostgresMigration.validate("ops", sql));
  }

  @Test
  void rejectsHiddenDirectoriesFlywayWouldSilentlySkip() throws IOException {
    migration();
    var hidden = Files.createDirectory(sql.resolve(".pending"));
    Files.writeString(hidden.resolve("V2__hidden.sql"), "SELECT 2;");
    assertThatIllegalArgumentException().isThrownBy(() -> PostgresMigration.validate("ops", sql));
  }

  @Test
  void rejectsUnreadableFilesFlywayWouldSilentlySkip() throws IOException {
    migration();
    var unreadable = Files.writeString(sql.resolve("V2__unreadable.sql"), "SELECT 2;");
    assumeTrue(unreadable.toFile().setReadable(false) && !Files.isReadable(unreadable));
    assertThatIllegalArgumentException().isThrownBy(() -> PostgresMigration.validate("ops", sql));
  }

  private void migration() throws IOException {
    Files.writeString(
        Files.createDirectory(sql.resolve("nested")).resolve("V1__init.sql"), "SELECT 1;");
  }
}
