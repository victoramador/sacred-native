cmake_minimum_required(VERSION 3.22)
project(sacred_ios_bootstrap LANGUAGES CXX)

# Bootstrap target until the Android runtime is wired for UIKit.
add_library(sacred-ios STATIC stub.cpp)
target_compile_features(sacred-ios PUBLIC cxx_std_20)
