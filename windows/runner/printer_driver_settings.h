#ifndef RUNNER_PRINTER_DRIVER_SETTINGS_H_
#define RUNNER_PRINTER_DRIVER_SETTINGS_H_

#include <windows.h>

#include <cstdint>
#include <string>
#include <vector>

namespace label_manager {

struct PrinterDriverIdentity {
  std::string name;
  std::string version;
  bool supports_app_settings = false;
};

struct PrinterDriverSettings {
  std::vector<uint8_t> devmode;
  std::string ticket;
  std::string capabilities;
};

PrinterDriverIdentity ReadPrinterDriverIdentity(HANDLE printer);
void ValidateAppPrinterMode(const std::vector<uint8_t>& mode);
PrinterDriverSettings ReadAppPrinterSettings(
    const std::wstring& printer_name, const std::vector<uint8_t>& mode);
PrinterDriverSettings UpdateAppPrinterSettings(
    const std::wstring& printer_name, const std::vector<uint8_t>& mode,
    const std::string& delta_ticket);

}  // namespace label_manager

#endif  // RUNNER_PRINTER_DRIVER_SETTINGS_H_
