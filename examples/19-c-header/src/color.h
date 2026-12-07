/* A C header the example imports: a struct and an enum, bound into Cryo
 * as `c::Rgb` and `c::Channel`. */

typedef struct Rgb {
    unsigned char red;
    unsigned char green;
    unsigned char blue;
} Rgb;

typedef enum Channel {
    CHANNEL_RED,
    CHANNEL_GREEN,
    CHANNEL_BLUE
} Channel;
