#include "meter.h"
#include "scale.h"

int meter_read(int scale) { return scaled(scale) + METER_OFFSET; }
