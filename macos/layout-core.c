#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv) {
    if (argc < 6) {
        fputs("usage: rettangolo-core MODE SCREEN_X SCREEN_Y SCREEN_WIDTH SCREEN_HEIGHT\n", stderr);
        return 2;
    }

    const char *mode = argv[1];
    double x = strtod(argv[2], NULL);
    double y = strtod(argv[3], NULL);
    double width = strtod(argv[4], NULL);
    double height = strtod(argv[5], NULL);
    double target_x = x;
    double target_y = y;
    double target_width = width;
    double target_height = height;

    if (strcmp(mode, "left") == 0) {
        target_width = width / 2.0;
    } else if (strcmp(mode, "right") == 0) {
        target_x = x + width / 2.0;
        target_width = width - width / 2.0;
    } else if (strcmp(mode, "up") == 0) {
        target_height = height / 2.0;
    } else if (strcmp(mode, "down") == 0) {
        target_y = y + height / 2.0;
        target_height = height - height / 2.0;
    } else if (strcmp(mode, "maximize") != 0) {
        return 2;
    }

    printf("%.17g %.17g %.17g %.17g\n", target_x, target_y, target_width, target_height);
    return 0;
}
