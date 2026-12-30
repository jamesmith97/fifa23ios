// See CommonDigest.h
#pragma once
#include <openssl/evp.h>
#include <stddef.h>
#include <string.h>
typedef EVP_CIPHER_CTX *CCCryptorRef;
typedef int CCCryptorStatus;
enum { kCCSuccess = 0, kCCError = -1, kCCEncrypt = 0, kCCDecrypt = 1, kCCAlgorithmAES = 0, kCCOptionECBMode = 2, kCCModeCTR = 4, ccNoPadding = 0, kCCModeOptionCTR_BE = 2 };
static inline CCCryptorStatus CCCrypt(int op, int alg, int opt, const void *key, size_t kl, const void *iv, const void *in, size_t n, void *out, size_t cap, size_t *moved) {
    (void)alg; (void)opt; (void)kl; (void)iv; (void)cap;
    EVP_CIPHER_CTX *c = EVP_CIPHER_CTX_new(); int l = 0;
    int ok = c && EVP_CipherInit_ex(c, EVP_aes_128_ecb(), NULL, key, NULL, op == kCCEncrypt) && EVP_CIPHER_CTX_set_padding(c, 0) && EVP_CipherUpdate(c, out, &l, in, (int)n);
    EVP_CIPHER_CTX_free(c); *moved = (size_t)l; return ok ? kCCSuccess : kCCError;
}
static inline CCCryptorStatus CCCryptorCreateWithMode(int op, int mode, int alg, int pad, const void *iv, const void *key, size_t kl, const void *tweak, size_t tl, int rounds, int opt, CCCryptorRef *out) {
    (void)op; (void)mode; (void)alg; (void)pad; (void)kl; (void)tweak; (void)tl; (void)rounds; (void)opt;
    *out = EVP_CIPHER_CTX_new(); return *out && EVP_EncryptInit_ex(*out, EVP_aes_128_ctr(), NULL, key, iv) ? kCCSuccess : kCCError;
}
static inline CCCryptorStatus CCCryptorUpdate(CCCryptorRef c, const void *in, size_t n, void *out, size_t cap, size_t *moved) {
    (void)cap; int l = 0; int ok = EVP_EncryptUpdate(c, out, &l, in, (int)n); *moved = (size_t)l; return ok ? kCCSuccess : kCCError;
}
static inline void CCCryptorRelease(CCCryptorRef c) { EVP_CIPHER_CTX_free(c); }
