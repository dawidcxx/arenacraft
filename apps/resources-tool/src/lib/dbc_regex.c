#define PCRE2_CODE_UNIT_WIDTH 8
#include <pcre2.h>

void* dbc_regex_compile(const unsigned char* pattern, size_t length)
{
  PCRE2_SIZE offset;
  int        status;
  return pcre2_compile(pattern, length, PCRE2_CASELESS | PCRE2_NEVER_UTF | PCRE2_NEVER_UCP, &status, &offset, NULL);
}

void dbc_regex_free(void* code) { pcre2_code_free(code); }

void* dbc_regex_match_data(void)
{
  // Only the overall match matters, not captured groups.
  return pcre2_match_data_create(1, NULL);
}

void dbc_regex_free_match_data(void* data) { pcre2_match_data_free(data); }

int dbc_regex_matches(const void* code, void* data, const unsigned char* name, size_t length)
{
  int status = pcre2_match(code, name, length, 0, 0, data, NULL);
  if (status >= 0)
    return 1;
  if (status == PCRE2_ERROR_NOMATCH)
    return 0;
  return -1;
}
