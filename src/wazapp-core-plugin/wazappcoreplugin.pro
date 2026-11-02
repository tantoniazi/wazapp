# WazAppCore QML Plugin
# Compatible with Qt4 (Harmattan) and Qt5/Qt6

TEMPLATE = lib
CONFIG += plugin c++11
TARGET = wazappcoreplugin

# Detect Qt version
QT_VERSION = $$[QT_VERSION]
QT_MAJOR_VERSION = $$section(QT_VERSION, ., 0, 0)

# Qt modules - use declarative for Qt4 and Qt5 (QML1)
QT += core declarative

equals(QT_MAJOR_VERSION, 4) {
    DEFINES += QT4_BUILD
    message("Building for Qt4 (Harmattan)")
} else {
    message("Building for Qt5 (using QtDeclarative/QML1)")
}

# Include paths
INCLUDEPATH += $$PWD/../../wazapp-core/include

# Library paths - adjust for cross-compilation
# Host build (x86_64)
LIBS += -L$$PWD/../../wazapp-core/target/release -lwazapp_core

# Cross-compilation for ARM (Harmattan) - uncomment when cross-compiling
# LIBS += -L$$PWD/../../wazapp-core/target/armv7-unknown-linux-musleabihf/release -lwazapp_core

# Output to Qt plugins directory
DESTDIR = $$[QT_INSTALL_PLUGINS]/wazapp

# Plugin metadata
PLUGIN_METADATA_FILE = $$PWD/wazappcoreplugin.json

SOURCES += \
    wazappcoreplugin.cpp \
    wazappcore.cpp

HEADERS += \
    wazappcoreplugin.h \
    wazappcore.h

# Install header for other projects
HEADERS += $$PWD/../../wazapp-core/include/wazapp_core.h

# Installation
target.path = $$[QT_INSTALL_PLUGINS]/wazapp
INSTALLS += target