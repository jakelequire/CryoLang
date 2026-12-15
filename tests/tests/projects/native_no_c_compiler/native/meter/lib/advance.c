#include "meter.h"

void meter_advance(meter_state *m, int by) {
    m->reading += by;
    m->total += 10L * by;
}
