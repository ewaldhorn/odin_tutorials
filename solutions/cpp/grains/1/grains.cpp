#include "grains.h"
#include <math.h>

namespace grains {
    unsigned long long square(int s) {
        return (unsigned long long)powl(2, s-1);
    }

    unsigned long long total() {
        return (unsigned long long)powl(2.0, 64.0);
    }
}  // namespace grains
