#ifndef WAZAPPCOREPLUGIN_H
#define WAZAPPCOREPLUGIN_H

#include <QQmlExtensionPlugin>

class WazAppCorePlugin : public QQmlExtensionPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID "org.qt-project.Qt.QQmlExtensionInterface" FILE "wazappcoreplugin.json")

public:
    void registerTypes(const char *uri) override;
};

#endif // WAZAPPCOREPLUGIN_H