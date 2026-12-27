Module: tls-sockets-test-suite
Synopsis: Certificates and keys for the tests, which are not used for anything else


// These were made with the openssl program, and are valid for 100 years unless noted. All are
// signed by $ca-certificate, whose key wasn't kept.

define constant $ca-certificate :: <string>
  = join(#("-----BEGIN CERTIFICATE-----",
           "MIIBojCCAUmgAwIBAgIUbhjucDOgUsHPi9Te+kafcybFMF8wCgYIKoZIzj0EAwIw",
           "HjEcMBoGA1UEAwwTdGxzLXNvY2tldHMgdGVzdCBDQTAgFw0yNjEyMjcwMDE3MDZa",
           "GA8yMTI2MTIwMzAwMTcwNlowHjEcMBoGA1UEAwwTdGxzLXNvY2tldHMgdGVzdCBD",
           "QTBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IABFHB20A6bUmZaaiq6vF4vJK3CiVU",
           "UqOU/3WI/YAkjW7itRdtB5E47U1/V2G6ZlhylCnYPCg1L9lzQMnf+FdIO8mjYzBh",
           "MB0GA1UdDgQWBBRMQbxqtNkmMSoMSOsy6mKDYR91YTAfBgNVHSMEGDAWgBRMQbxq",
           "tNkmMSoMSOsy6mKDYR91YTAPBgNVHRMBAf8EBTADAQH/MA4GA1UdDwEB/wQEAwIC",
           "BDAKBggqhkjOPQQDAgNHADBEAiAw6G8rwFYTOnUeJiPza8HVP/lBhcuvAu7sYK10",
           "Q0oU5wIgTlydq5gcp3/J0asjYGGipMsAue5XtP/VwaeZYNgg0+M=",
           "-----END CERTIFICATE-----",
           ""),
         "\n");

// For server.test and 127.0.0.1.
define constant $server-certificate :: <string>
  = join(#("-----BEGIN CERTIFICATE-----",
           "MIIBjDCCATGgAwIBAgIBAjAKBggqhkjOPQQDAjAeMRwwGgYDVQQDDBN0bHMtc29j",
           "a2V0cyB0ZXN0IENBMCAXDTI2MTIyNzAwMTcwNloYDzIxMjYxMjAzMDAxNzA2WjAR",
           "MQ8wDQYDVQQDDAZzZXJ2ZXIwWTATBgcqhkjOPQIBBggqhkjOPQMBBwNCAARzKTUk",
           "D9ebQbm54aOmmf+DKDuzz2SY1itbQQjJFtfWmPRJoPGXvbah+SCW8kylGlLJYhDm",
           "fq8nuJAgRLAeNQ8To2swaTAcBgNVHREEFTATggtzZXJ2ZXIudGVzdIcEfwAAATAJ",
           "BgNVHRMEAjAAMB0GA1UdDgQWBBSJlDPZ/Rj3RLyJhF2bp2sSnzs3ETAfBgNVHSME",
           "GDAWgBRMQbxqtNkmMSoMSOsy6mKDYR91YTAKBggqhkjOPQQDAgNJADBGAiEAxVKX",
           "nndBkq7WMjMWBBYxK6uQpZng4F8MvD15ajyoj9gCIQCh0dcJiYDk+TY7DSt/5uMD",
           "inFFrN7vyrLDhRqYfO25Ew==",
           "-----END CERTIFICATE-----",
           ""),
         "\n");

define constant $server-key :: <string>
  = join(#("-----BEGIN PRIVATE KEY-----",
           "MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQg90aqJP/8KfNJmys1",
           "tNbJjOxSBp2AL0Mb/q0yr6LpbJuhRANCAARzKTUkD9ebQbm54aOmmf+DKDuzz2SY",
           "1itbQQjJFtfWmPRJoPGXvbah+SCW8kylGlLJYhDmfq8nuJAgRLAeNQ8T",
           "-----END PRIVATE KEY-----",
           ""),
         "\n");

// For other.test and *.wild.test.
define constant $other-certificate :: <string>
  = join(#("-----BEGIN CERTIFICATE-----",
           "MIIBkDCCATagAwIBAgIBAzAKBggqhkjOPQQDAjAeMRwwGgYDVQQDDBN0bHMtc29j",
           "a2V0cyB0ZXN0IENBMCAXDTI2MTIyNzAwMTcwNloYDzIxMjYxMjAzMDAxNzA2WjAQ",
           "MQ4wDAYDVQQDDAVvdGhlcjBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IABB13xrmb",
           "4HHL0wyxWRGxLY+ITquN62s+TLS2FauMlhW3Gi2ROrmp9T7tl/5ucNx6QZMIlLg9",
           "hidmC5oeikfkx+ajcTBvMCIGA1UdEQQbMBmCCm90aGVyLnRlc3SCCyoud2lsZC50",
           "ZXN0MAkGA1UdEwQCMAAwHQYDVR0OBBYEFETYV3zN4yd1frTBA8kVEzaUrWMrMB8G",
           "A1UdIwQYMBaAFExBvGq02SYxKgxI6zLqYoNhH3VhMAoGCCqGSM49BAMCA0gAMEUC",
           "IQDUsYWND6BPyiUuGHJkdcy8SBZCSpUq6RH/7HH0BY3h2wIgSSXwfmJLatF911Kv",
           "ttiltfFj33Tq2+IzLvj1IYhfLpc=",
           "-----END CERTIFICATE-----",
           ""),
         "\n");

define constant $other-key :: <string>
  = join(#("-----BEGIN PRIVATE KEY-----",
           "MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgmzY9mv4crFV5Y+nD",
           "S1AI1VgYFX4NN4iXt5jZ6GYhS1yhRANCAAQdd8a5m+Bxy9MMsVkRsS2PiE6rjetr",
           "Pky0thWrjJYVtxotkTq5qfU+7Zf+bnDcekGTCJS4PYYnZguaHopH5Mfm",
           "-----END PRIVATE KEY-----",
           ""),
         "\n");

// For server.test, in 2020.
define constant $expired-certificate :: <string>
  = join(#("-----BEGIN CERTIFICATE-----",
           "MIIBgzCCASqgAwIBAgIBBDAKBggqhkjOPQQDAjAeMRwwGgYDVQQDDBN0bHMtc29j",
           "a2V0cyB0ZXN0IENBMB4XDTIwMDEwMTAwMDAwMFoXDTIwMDEwMjAwMDAwMFowEjEQ",
           "MA4GA1UEAwwHZXhwaXJlZDBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IABAAFG6qo",
           "Fq028aQIs+HEl+Zt2hmBMfCtuOaeWyLyKxMm0duoSAwpf5mmizTqd/ix2CxFz1ur",
           "WtzGlAfp1IYc4gKjZTBjMBYGA1UdEQQPMA2CC3NlcnZlci50ZXN0MAkGA1UdEwQC",
           "MAAwHQYDVR0OBBYEFKVLdf/hMN+cu9ocYdBIlrs8zB7qMB8GA1UdIwQYMBaAFExB",
           "vGq02SYxKgxI6zLqYoNhH3VhMAoGCCqGSM49BAMCA0cAMEQCIHD2V+PkH9h6fEZO",
           "2YL0W7z65wxbmbtAYudIeYwiCTiLAiBrU0HgEt0mb2IBumzx3e7cauyjScMvPyYq",
           "NThf6BhRXA==",
           "-----END CERTIFICATE-----",
           ""),
         "\n");

define constant $expired-key :: <string>
  = join(#("-----BEGIN PRIVATE KEY-----",
           "MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgimuS4oBndrebWYFS",
           "4S8MJiXbItXKZPHk2gyCnd60iY+hRANCAAQABRuqqBatNvGkCLPhxJfmbdoZgTHw",
           "rbjmnlsi8isTJtHbqEgMKX+Zpos06nf4sdgsRc9bq1rcxpQH6dSGHOIC",
           "-----END PRIVATE KEY-----",
           ""),
         "\n");

// The same as $server-key, encrypted with a password.
define constant $locked-key :: <string>
  = join(#("-----BEGIN ENCRYPTED PRIVATE KEY-----",
           "MIH0MF8GCSqGSIb3DQEFDTBSMDEGCSqGSIb3DQEFDDAkBBBQpNwdgfN2Z7Xie98s",
           "jMFhAgIIADAMBggqhkiG9w0CCQUAMB0GCWCGSAFlAwQBKgQQrn9rjsTQGyTLFDav",
           "ALzj6QSBkPebHJ253rPP62zXh6f/ITmtoXQpmuj5VBkVO4bEfdCYwEDa3Jf/dIjc",
           "pnmcqFzOD6mJb/YG8A1z8pm7FYxNNgKbXhzmE8tN6GBHzU00geasLmX+Xoz4EUGI",
           "uoxQkEPdedX7oAX9i35YQkqkMtLX8c/g/SFks8eNT5ccEGlq6dzqfuTwwlNbQO5v",
           "BqpVIW6yiw==",
           "-----END ENCRYPTED PRIVATE KEY-----",
           ""),
         "\n");
