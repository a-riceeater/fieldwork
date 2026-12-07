# Per-generator CPack settings (CPACK_PROJECT_CONFIG_FILE). The ZIP unpacks into one versioned
# folder; the MSI installs straight into Program Files\Fieldwork.
if(CPACK_GENERATOR STREQUAL "WIX")
    set(CPACK_INCLUDE_TOPLEVEL_DIRECTORY OFF)
endif()
