# Project-level configuration.
cmake_minimum_required(VERSION 3.14)
project(gloubitv LANGUAGES CXX)

# The name of the executable created for the application. Change this to change
# the on-disk name of your application.
set(BINARY_NAME "GloubiTV")

# Explicitly opt in to modern CMake behaviors to avoid warnings with recent
# versions of CMake.
cmake_policy(VERSION 3.14...3.25)

# Define build configuration option.
get_property(IS_MULTICONFIG GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
if(IS_MULTICONFIG)
  set(CMAKE_CONFIGURATION_TYPES "Debug;Profile;Release"
    CACHE STRING "" FORCE)
else()
  if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE "Debug" CACHE
      STRING "Flutter build mode" FORCE)
    set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS
      "Debug" "Profile" "Release")
  endif()
endif()
# Define settings for the Profile build mode.
set(CMAKE_EXE_LINKER_FLAGS_PROFILE "${CMAKE_EXE_LINKER_FLAGS_RELEASE}")
set(CMAKE_SHARED_LINKER_FLAGS_PROFILE "${CMAKE_SHARED_LINKER_FLAGS_RELEASE}")
set(CMAKE_C_FLAGS_PROFILE "${CMAKE_C_FLAGS_RELEASE}")
set(CMAKE_CXX_FLAGS_PROFILE "${CMAKE_CXX_FLAGS_RELEASE}")

# Use Unicode for all projects.
add_definitions(-DUNICODE -D_UNICODE)

# Compilation settings that should be applied to most targets.
#
# Be cautious about adding new options here, as plugins use this function by
# default. In most cases, you should add new options to specific targets instead
# of modifying this function.
function(APPLY_STANDARD_SETTINGS TARGET)
  target_compile_features(${TARGET} PUBLIC cxx_std_17)
  target_compile_options(${TARGET} PRIVATE /W4 /WX /wd"4100")
  target_compile_options(${TARGET} PRIVATE /EHsc)
  target_compile_definitions(${TARGET} PRIVATE "_HAS_EXCEPTIONS=0")
  target_compile_definitions(${TARGET} PRIVATE "$<$<CONFIG:Debug>:_DEBUG>")
endfunction()

# Flutter library and tool build rules.
set(FLUTTER_MANAGED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/flutter")
add_subdirectory(${FLUTTER_MANAGED_DIR})

# Application build; see runner/CMakeLists.txt.
add_subdirectory("runner")


# Generated plugin build rules, which manage building the plugins and adding
# them to the application.
include(flutter/generated_plugins.cmake)


# === Installation ===
# Support files are copied into place next to the executable, so that it can
# run in place. This is done instead of making a separate bundle (as on Linux)
# so that building and running from within Visual Studio will work.
set(BUILD_BUNDLE_DIR "$<TARGET_FILE_DIR:${BINARY_NAME}>")
# Make the "install" step default, as it's required to run.
set(CMAKE_VS_INCLUDE_INSTALL_TO_DEFAULT_BUILD 1)
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT)
  set(CMAKE_INSTALL_PREFIX "${BUILD_BUNDLE_DIR}" CACHE PATH "..." FORCE)
endif()

set(INSTALL_BUNDLE_DATA_DIR "${CMAKE_INSTALL_PREFIX}/data")
set(INSTALL_BUNDLE_LIB_DIR "${CMAKE_INSTALL_PREFIX}")

install(TARGETS ${BINARY_NAME} RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_ICU_DATA_FILE}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

if(PLUGIN_BUNDLED_LIBRARIES)
  install(FILES "${PLUGIN_BUNDLED_LIBRARIES}"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()

# Lecteur vidéo complet. media_kit embarque une libmpv allégée, sans
# décodeur TrueHD ni DTS (pistes principales des Blu-ray) : on la remplace
# par la build complète de mpv (shinchiro/mpv-winbuild-cmake, celle que
# propose mpv.io). Téléchargée une fois au premier build, vérifiée (SHA-256),
# puis gardée dans le dossier de build. Hors ligne : on garde celle de
# media_kit (avertissement). Désactivable : -DGLOUBI_FULL_LIBMPV=OFF.
option(GLOUBI_FULL_LIBMPV "Remplacer la libmpv de media_kit par une build complète" ON)
if(GLOUBI_FULL_LIBMPV)
  set(GLOUBI_LIBMPV "mpv-dev-x86_64-20261210-git-afd386480c.7z")
  set(GLOUBI_LIBMPV_URL
    "https://github.com/shinchiro/mpv-winbuild-cmake/releases/download/20261210/${GLOUBI_LIBMPV}")
  set(GLOUBI_LIBMPV_SHA256
    "9f7cb0c52e4e1297aa5ab2e33fe59273b81646a8d93b9361042d8d4c875d3af5")
  set(GLOUBI_LIBMPV_ARCHIVE "${CMAKE_BINARY_DIR}/${GLOUBI_LIBMPV}")
  set(GLOUBI_LIBMPV_DIR "${CMAKE_BINARY_DIR}/libmpv-full")
  set(GLOUBI_LIBMPV_DLL "${GLOUBI_LIBMPV_DIR}/libmpv-2.dll")
  if(NOT EXISTS "${GLOUBI_LIBMPV_DLL}")
    if(NOT EXISTS "${GLOUBI_LIBMPV_ARCHIVE}")
      message(STATUS "Téléchargement de la libmpv complète (${GLOUBI_LIBMPV})...")
      file(DOWNLOAD "${GLOUBI_LIBMPV_URL}" "${GLOUBI_LIBMPV_ARCHIVE}.part"
        EXPECTED_HASH SHA256=${GLOUBI_LIBMPV_SHA256}
        STATUS GLOUBI_LIBMPV_STATUS)
      list(GET GLOUBI_LIBMPV_STATUS 0 GLOUBI_LIBMPV_CODE)
      if(GLOUBI_LIBMPV_CODE EQUAL 0)
        file(RENAME "${GLOUBI_LIBMPV_ARCHIVE}.part" "${GLOUBI_LIBMPV_ARCHIVE}")
      else()
        file(REMOVE "${GLOUBI_LIBMPV_ARCHIVE}.part")
        message(WARNING "libmpv complète non téléchargée (${GLOUBI_LIBMPV_STATUS}) : "
          "la libmpv allégée de media_kit est gardée (pas de TrueHD ni de DTS).")
      endif()
    endif()
    if(EXISTS "${GLOUBI_LIBMPV_ARCHIVE}")
      file(MAKE_DIRECTORY "${GLOUBI_LIBMPV_DIR}")
      file(ARCHIVE_EXTRACT INPUT "${GLOUBI_LIBMPV_ARCHIVE}"
        DESTINATION "${GLOUBI_LIBMPV_DIR}" PATTERNS "libmpv-2.dll")
    endif()
  endif()
  if(EXISTS "${GLOUBI_LIBMPV_DLL}")
    # Après les bibliothèques des plugins : écrase celle de media_kit.
    install(FILES "${GLOUBI_LIBMPV_DLL}"
      DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
      COMPONENT Runtime)
  endif()
endif()

# Copy the native assets provided by the build.dart from all packages.
set(NATIVE_ASSETS_DIR "${PROJECT_BUILD_DIR}native_assets/windows/")
install(DIRECTORY "${NATIVE_ASSETS_DIR}"
   DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
   COMPONENT Runtime)

# Fully re-copy the assets directory on each build to avoid having stale files
# from a previous install.
set(FLUTTER_ASSET_DIR_NAME "flutter_assets")
install(CODE "
  file(REMOVE_RECURSE \"${INSTALL_BUNDLE_DATA_DIR}/${FLUTTER_ASSET_DIR_NAME}\")
  " COMPONENT Runtime)
install(DIRECTORY "${PROJECT_BUILD_DIR}/${FLUTTER_ASSET_DIR_NAME}"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}" COMPONENT Runtime)

# Install the AOT library on non-Debug builds only.
install(FILES "${AOT_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  CONFIGURATIONS Profile;Release
  COMPONENT Runtime)
