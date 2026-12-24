/* v06x всегда слушает порт 4000 (отладчик gdb): второй экземпляр падает на
   bind. Стенду отладчик не нужен - берём любой свободный порт. Подставляет
   run.py через DYLD_INSERT_LIBRARIES. */
#include <netinet/in.h>
#include <sys/socket.h>

static int bind0(int s, const struct sockaddr *a, socklen_t n)
{
    struct sockaddr_in b;
    if (a->sa_family == AF_INET && n >= sizeof b) {
        b = *(const struct sockaddr_in *)a;
        if (b.sin_port == htons(4000))
            b.sin_port = 0;
        return bind(s, (const struct sockaddr *)&b, sizeof b);
    }
    return bind(s, a, n);
}

__attribute__((used, section("__DATA,__interpose")))
static const struct { const void *to, *from; } tab[] = {{ (const void *)bind0, (const void *)bind }};
