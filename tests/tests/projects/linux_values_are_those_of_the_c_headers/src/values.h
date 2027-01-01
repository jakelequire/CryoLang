// The values as the C headers have them, each by a name of its own.
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <netdb.h>
#include <netinet/in.h>
#include <poll.h>
#include <pthread.h>
#include <pwd.h>
#include <signal.h>
#include <sys/epoll.h>
#include <sys/eventfd.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/select.h>
#include <sys/signalfd.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/un.h>
#include <termios.h>
#include <unistd.h>

#define C_SIZEOF_SIGSET_T ((long long)sizeof(sigset_t))
#define C_SIZEOF_SIGACTION ((long long)sizeof(struct sigaction))
#define C_SIZEOF_STAT ((long long)sizeof(struct stat))
#define C_SIZEOF_SOCKADDR_IN ((long long)sizeof(struct sockaddr_in))
#define C_SIZEOF_SOCKADDR_IN6 ((long long)sizeof(struct sockaddr_in6))
#define C_SIZEOF_SOCKADDR_STORAGE ((long long)sizeof(struct sockaddr_storage))
#define C_SIZEOF_SOCKADDR_UN ((long long)sizeof(struct sockaddr_un))
#define C_SIZEOF_ADDRINFO ((long long)sizeof(struct addrinfo))
#define C_SIZEOF_FD_SET ((long long)sizeof(fd_set))
#define C_SIZEOF_EPOLL_EVENT ((long long)sizeof(struct epoll_event))
#define C_SIZEOF_SIGNALFD_SIGINFO ((long long)sizeof(struct signalfd_siginfo))
#define C_SIZEOF_TERMIOS ((long long)sizeof(struct termios))
#define C_SIZEOF_PASSWD ((long long)sizeof(struct passwd))
#define C_SIZEOF_GROUP ((long long)sizeof(struct group))
#define C_SIZEOF_PTHREAD_ATTR_T ((long long)sizeof(pthread_attr_t))
#define C_SIZEOF_PTHREAD_BARRIERATTR_T ((long long)sizeof(pthread_barrierattr_t))
#define C_SIZEOF_PTHREAD_BARRIER_T ((long long)sizeof(pthread_barrier_t))
#define C_SIZEOF_PTHREAD_CONDATTR_T ((long long)sizeof(pthread_condattr_t))
#define C_SIZEOF_PTHREAD_COND_T ((long long)sizeof(pthread_cond_t))
#define C_SIZEOF_PTHREAD_KEY_T ((long long)sizeof(pthread_key_t))
#define C_SIZEOF_PTHREAD_MUTEXATTR_T ((long long)sizeof(pthread_mutexattr_t))
#define C_SIZEOF_PTHREAD_MUTEX_T ((long long)sizeof(pthread_mutex_t))
#define C_SIZEOF_PTHREAD_ONCE_T ((long long)sizeof(pthread_once_t))
#define C_SIZEOF_PTHREAD_RWLOCKATTR_T ((long long)sizeof(pthread_rwlockattr_t))
#define C_SIZEOF_PTHREAD_RWLOCK_T ((long long)sizeof(pthread_rwlock_t))
#define C_SIZEOF_PTHREAD_SPINLOCK_T ((long long)sizeof(pthread_spinlock_t))
#define C_SIZEOF_PTHREAD_T ((long long)sizeof(pthread_t))

#define C_O_CREAT ((long long)(O_CREAT))
#define C_O_EXCL ((long long)(O_EXCL))
#define C_O_TRUNC ((long long)(O_TRUNC))
#define C_O_APPEND ((long long)(O_APPEND))
#define C_O_NONBLOCK ((long long)(O_NONBLOCK))
#define C_O_CLOEXEC ((long long)(O_CLOEXEC))
#define C_O_DIRECT ((long long)(O_DIRECT))
#define C_O_DIRECTORY ((long long)(O_DIRECTORY))
#define C_O_NOFOLLOW ((long long)(O_NOFOLLOW))
#define C_O_TMPFILE ((long long)(O_TMPFILE))
#define C_O_PATH ((long long)(O_PATH))
#define C_AT_FDCWD ((long long)(AT_FDCWD))
#define C_MAP_ANONYMOUS ((long long)(MAP_ANONYMOUS))
#define C_MAP_STACK ((long long)(MAP_STACK))
#define C_MAP_NORESERVE ((long long)(MAP_NORESERVE))
#define C_SIGBUS ((long long)(SIGBUS))
#define C_SIGCHLD ((long long)(SIGCHLD))
#define C_SIGUSR1 ((long long)(SIGUSR1))
#define C_SA_SIGINFO ((long long)(SA_SIGINFO))
#define C_SA_ONSTACK ((long long)(SA_ONSTACK))
#define C_SA_RESTART ((long long)(SA_RESTART))
#define C_EAGAIN ((long long)(EAGAIN))
#define C_ETIMEDOUT ((long long)(ETIMEDOUT))
#define C_EINPROGRESS ((long long)(EINPROGRESS))
#define C_ELOOP ((long long)(ELOOP))
#define C_SO_REUSEADDR ((long long)(SO_REUSEADDR))
#define C_SO_ERROR ((long long)(SO_ERROR))
#define C_SO_KEEPALIVE ((long long)(SO_KEEPALIVE))
#define C_TIOCGWINSZ ((long long)(TIOCGWINSZ))
#define C_EPOLLET ((long long)(EPOLLET))
#define C_EPOLLONESHOT ((long long)(EPOLLONESHOT))
#define C_EFD_NONBLOCK ((long long)(EFD_NONBLOCK))

#define C_SYS_read ((long long)(SYS_read))
#define C_SYS_write ((long long)(SYS_write))
#define C_SYS_openat ((long long)(SYS_openat))
#define C_SYS_close ((long long)(SYS_close))
#define C_SYS_fstat ((long long)(SYS_fstat))
#define C_SYS_lseek ((long long)(SYS_lseek))
#define C_SYS_mmap ((long long)(SYS_mmap))
#define C_SYS_mprotect ((long long)(SYS_mprotect))
#define C_SYS_munmap ((long long)(SYS_munmap))
#define C_SYS_ioctl ((long long)(SYS_ioctl))
#define C_SYS_pread64 ((long long)(SYS_pread64))
#define C_SYS_pwrite64 ((long long)(SYS_pwrite64))
#define C_SYS_readv ((long long)(SYS_readv))
#define C_SYS_writev ((long long)(SYS_writev))
#define C_SYS_dup3 ((long long)(SYS_dup3))
#define C_SYS_pipe2 ((long long)(SYS_pipe2))
#define C_SYS_nanosleep ((long long)(SYS_nanosleep))
#define C_SYS_getpid ((long long)(SYS_getpid))
#define C_SYS_socket ((long long)(SYS_socket))
#define C_SYS_connect ((long long)(SYS_connect))
#define C_SYS_accept4 ((long long)(SYS_accept4))
#define C_SYS_sendto ((long long)(SYS_sendto))
#define C_SYS_recvfrom ((long long)(SYS_recvfrom))
#define C_SYS_bind ((long long)(SYS_bind))
#define C_SYS_listen ((long long)(SYS_listen))
#define C_SYS_clone ((long long)(SYS_clone))
#define C_SYS_execve ((long long)(SYS_execve))
#define C_SYS_exit ((long long)(SYS_exit))
#define C_SYS_wait4 ((long long)(SYS_wait4))
#define C_SYS_kill ((long long)(SYS_kill))
#define C_SYS_fcntl ((long long)(SYS_fcntl))
#define C_SYS_ftruncate ((long long)(SYS_ftruncate))
#define C_SYS_getcwd ((long long)(SYS_getcwd))
#define C_SYS_unlinkat ((long long)(SYS_unlinkat))
#define C_SYS_renameat2 ((long long)(SYS_renameat2))
#define C_SYS_gettid ((long long)(SYS_gettid))
#define C_SYS_futex ((long long)(SYS_futex))
#define C_SYS_getdents64 ((long long)(SYS_getdents64))
#define C_SYS_epoll_create1 ((long long)(SYS_epoll_create1))
#define C_SYS_epoll_ctl ((long long)(SYS_epoll_ctl))
#define C_SYS_epoll_pwait ((long long)(SYS_epoll_pwait))
#define C_SYS_eventfd2 ((long long)(SYS_eventfd2))
#define C_SYS_exit_group ((long long)(SYS_exit_group))
#define C_SYS_getrandom ((long long)(SYS_getrandom))
#define C_SYS_statx ((long long)(SYS_statx))
#define C_SYS_clone3 ((long long)(SYS_clone3))
