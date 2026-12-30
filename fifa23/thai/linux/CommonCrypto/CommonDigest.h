// The parts of Apple's CommonCrypto that touchline23's nxrom.c uses, on OpenSSL, so that game files can be read on a Linux runner
#pragma once
#include <openssl/sha.h>
#define CC_SHA256_DIGEST_LENGTH SHA256_DIGEST_LENGTH
#define CC_SHA256_CTX SHA256_CTX
#define CC_SHA256_Init SHA256_Init
#define CC_SHA256_Update SHA256_Update
#define CC_SHA256_Final SHA256_Final
#define CC_SHA256 SHA256
#define CC_LONG size_t
