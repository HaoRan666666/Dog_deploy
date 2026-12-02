# motorsConfig.cmake
#
# Config file for motors
#
# Defines the IMPORTED target: motors::motors

# Check if we already have the target
if(TARGET motors::motors)
    return()
endif()

# Compute the installation prefix relative to this file
get_filename_component(CURRENT_DIR "${CMAKE_CURRENT_LIST_FILE}" PATH)
get_filename_component(_INSTALL_PREFIX "${CURRENT_DIR}/../../../" ABSOLUTE)

set(motors_INCLUDE_DIR "${_INSTALL_PREFIX}/include")
set(motors_LIB_DIR     "${_INSTALL_PREFIX}/lib")

# Find dependencies
include(CMakeFindDependencyMacro)
find_dependency(fmt)
# spdlog replaced by built-in logger.hpp (backed by fmt)
find_dependency(Eigen3)

# Helper function to find and add libraries
function(_add_imported_lib _lib_name)
    find_library(LIB_${_lib_name}
        NAMES ${_lib_name}
        PATHS ${motors_LIB_DIR}
        NO_DEFAULT_PATH
    )
    if(LIB_${_lib_name})
        list(APPEND motors_LIBRARIES ${LIB_${_lib_name}})
        set(motors_LIBRARIES ${motors_LIBRARIES} PARENT_SCOPE)
    else()
        message(WARNING "Could not find motors library: ${_lib_name}")
    endif()
endfunction()

# Find all component libraries
set(motors_LIBRARIES "")
_add_imported_lib(motors)
_add_imported_lib(lro_motors)
_add_imported_lib(lingzu_motors)
_add_imported_lib(motors_can)
_add_imported_lib(motors_canfd)

# Create the INTERFACE target
add_library(motors::motors INTERFACE IMPORTED)

target_include_directories(motors::motors INTERFACE ${motors_INCLUDE_DIR})
target_link_libraries(motors::motors INTERFACE
    ${motors_LIBRARIES}
    fmt::fmt
    Eigen3::Eigen
)

message(STATUS "Found motors: ${_INSTALL_PREFIX}")
