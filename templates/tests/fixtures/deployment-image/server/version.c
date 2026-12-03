#include <stdio.h>

int main(void) {
    char version[32];
    FILE *source = fopen("/VERSION", "r");
    if (source == NULL) {
        return 1;
    }

    int status = fgets(version, sizeof version, source) == NULL || fputs(version, stdout) == EOF;
    return fclose(source) == EOF || status;
}
