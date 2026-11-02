#include "wazappcoreplugin.h"
#include "wazappcore.h"
#include <qqml.h>

void WazAppCorePlugin::registerTypes(const char *uri)
{
    // Register the WazAppCore type for QML
    qmlRegisterType<WazAppCore>(uri, 1, 0, "WazAppCore");
    
    // Register enums if needed
    qmlRegisterUncreatableType<WazAppCore>(uri, 1, 0, "WazAppCoreEvents", 
        "WazAppCoreEvents is an enum namespace");
}