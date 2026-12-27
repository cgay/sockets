Library: tls-sockets
Target-type: dll
Files: tls-library
       tls-c-ffi
       tls-errors
       tls-contexts
       tls-sockets
C-source-files: tls-helpers.c
C-libraries: -lssl
             -lcrypto
