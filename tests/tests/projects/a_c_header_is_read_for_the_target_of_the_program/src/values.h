#if defined(_WIN32)
#define C_SYSTEM 1
#elif defined(__linux__)
#define C_SYSTEM 2
#else
#define C_SYSTEM 3
#endif

#if defined(__aarch64__)
#define C_IS_ARM64 1
#else
#define C_IS_ARM64 0
#endif

#define C_LONG ((int)sizeof(long))
#define C_WIDE ((int)sizeof(L'a'))

#define C_LEAST_CHAR ((int)(char)200)

typedef struct Pair { long first; char second; } Pair;
