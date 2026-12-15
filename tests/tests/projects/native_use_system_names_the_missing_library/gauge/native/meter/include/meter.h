#ifndef METER_H
#define METER_H

#define METER_ORIGIN 2

typedef struct meter_state {
    int reading;
    long total;
} meter_state;

int meter_read(int scale);
void meter_advance(meter_state *m, int by);

#endif
