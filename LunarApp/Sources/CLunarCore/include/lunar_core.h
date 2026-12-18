#ifndef LUNAR_CORE_H
#define LUNAR_CORE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct LunarStore LunarStore;

LunarStore* lunar_store_open(const char* db_path, char** err_out);
void lunar_store_close(LunarStore* store);

char* lunar_store_call(LunarStore* store, const char* op, const char* payload_json, char** err_out);

uint8_t* lunar_store_backup(LunarStore* store, size_t* len_out, char** err_out);
char* lunar_store_restore(LunarStore* store, const uint8_t* data, size_t len, char** err_out);
char* lunar_store_import_apkg(LunarStore* store, const uint8_t* data, size_t len, const char* opts_json, char** err_out);
char* lunar_store_preview_apkg(LunarStore* store, const uint8_t* data, size_t len, const char* opts_json, char** err_out);

void lunar_free_string(char* ptr);
void lunar_free_bytes(uint8_t* ptr, size_t len);

#ifdef __cplusplus
}
#endif

#endif /* LUNAR_CORE_H */
