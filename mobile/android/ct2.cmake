if(PROJECT_NAME STREQUAL "ctranslate2")
  set_property(SOURCE src/thread_pool.cc APPEND PROPERTY COMPILE_OPTIONS
    -include "${CMAKE_CURRENT_LIST_DIR}/affinity.h")
endif()
