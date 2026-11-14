#include "printer_driver_settings.h"

#include <prntvpt.h>
#include <wrl/client.h>

#include <cstring>
#include <limits>
#include <stdexcept>

namespace label_manager {
namespace {

using Microsoft::WRL::ComPtr;

void Check(HRESULT result, const char* operation) {
  if (FAILED(result)) {
    throw std::runtime_error(std::string(operation) + " failed: " +
                             std::to_string(static_cast<unsigned long>(result)));
  }
}

class TicketProvider {
 public:
  explicit TicketProvider(const std::wstring& name) {
    const HRESULT initialized = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    uninitialize_ = SUCCEEDED(initialized);
    if (initialized != RPC_E_CHANGED_MODE) Check(initialized, "CoInitializeEx");
    const HRESULT opened = PTOpenProvider(name.c_str(), 1, &provider_);
    if (FAILED(opened)) {
      if (uninitialize_) CoUninitialize();
      Check(opened, "PTOpenProvider");
    }
  }
  ~TicketProvider() {
    PTCloseProvider(provider_);
    if (uninitialize_) CoUninitialize();
  }
  HPTPROVIDER get() const { return provider_; }

 private:
  HPTPROVIDER provider_ = nullptr;
  bool uninitialize_ = false;
};

ComPtr<IStream> Stream(const std::string& text = {}) {
  ComPtr<IStream> stream;
  Check(CreateStreamOnHGlobal(nullptr, TRUE, &stream), "CreateStreamOnHGlobal");
  if (!text.empty()) {
    ULONG written = 0;
    Check(stream->Write(text.data(), static_cast<ULONG>(text.size()), &written),
          "Write PrintTicket");
    if (written != text.size()) throw std::runtime_error("Incomplete PrintTicket");
  }
  Check(stream->Seek({}, STREAM_SEEK_SET, nullptr), "Seek PrintTicket");
  return stream;
}

std::string Text(IStream* stream) {
  STATSTG stat{};
  Check(stream->Stat(&stat, STATFLAG_NONAME), "Stat PrintTicket");
  if (stat.cbSize.QuadPart > 16 * 1024 * 1024) {
    throw std::runtime_error("PrintTicket exceeds size limit");
  }
  std::string text(static_cast<size_t>(stat.cbSize.QuadPart), '\0');
  Check(stream->Seek({}, STREAM_SEEK_SET, nullptr), "Seek PrintTicket");
  ULONG read = 0;
  Check(stream->Read(text.data(), static_cast<ULONG>(text.size()), &read),
        "Read PrintTicket");
  if (read != text.size()) throw std::runtime_error("Incomplete PrintTicket read");
  return text;
}

ComPtr<IStream> Ticket(HPTPROVIDER provider, const std::vector<uint8_t>& mode) {
  ValidateAppPrinterMode(mode);
  auto ticket = Stream();
  Check(PTConvertDevModeToPrintTicket(
            provider, static_cast<ULONG>(mode.size()),
            reinterpret_cast<PDEVMODE>(const_cast<uint8_t*>(mode.data())),
            kPTJobScope, ticket.Get()),
        "PTConvertDevModeToPrintTicket");
  Check(ticket->Seek({}, STREAM_SEEK_SET, nullptr), "Seek converted PrintTicket");
  return ticket;
}

PrinterDriverSettings Snapshot(HPTPROVIDER provider,
                               const std::vector<uint8_t>& mode) {
  auto ticket = Ticket(provider, mode);
  auto capabilities = Stream();
  BSTR message = nullptr;
  const HRESULT result = PTGetPrintCapabilities(
      provider, ticket.Get(), capabilities.Get(), &message);
  SysFreeString(message);
  Check(result, "PTGetPrintCapabilities");
  return {mode, Text(ticket.Get()), Text(capabilities.Get())};
}

std::string Utf8(const wchar_t* text) {
  const int count = WideCharToMultiByte(CP_UTF8, 0, text, -1, nullptr, 0,
                                      nullptr, nullptr);
  if (count <= 0) throw std::runtime_error("Invalid printer driver name");
  std::string result(static_cast<size_t>(count), '\0');
  WideCharToMultiByte(CP_UTF8, 0, text, -1, result.data(), count, nullptr, nullptr);
  result.pop_back();
  return result;
}

}  // namespace

PrinterDriverIdentity ReadPrinterDriverIdentity(HANDLE printer) {
  DWORD size = 0;
  GetPrinterDriverW(printer, nullptr, 6, nullptr, 0, &size);
  if (size == 0) throw std::runtime_error("Could not size printer driver info");
  std::vector<uint8_t> buffer(size);
  if (!GetPrinterDriverW(printer, nullptr, 6, buffer.data(), size, &size)) {
    throw std::runtime_error("Could not read printer driver info: " +
                             std::to_string(GetLastError()));
  }
  const auto* info = reinterpret_cast<DRIVER_INFO_6W*>(buffer.data());
  const bool supported = _wcsicmp(info->pName, L"Godex G500") == 0;
  return {Utf8(info->pName), std::to_string(info->dwlDriverVersion), supported};
}

void ValidateAppPrinterMode(const std::vector<uint8_t>& mode) {
  if (mode.size() < sizeof(DEVMODEW) || mode.size() > 4 * 1024 * 1024) {
    throw std::runtime_error("Invalid app printer DEVMODE size");
  }
  const auto* value = reinterpret_cast<const DEVMODEW*>(mode.data());
  if (value->dmSize < sizeof(DEVMODEW) ||
      static_cast<size_t>(value->dmSize) + value->dmDriverExtra != mode.size()) {
    throw std::runtime_error("Invalid app printer DEVMODE layout");
  }
}

PrinterDriverSettings ReadAppPrinterSettings(
    const std::wstring& printer_name, const std::vector<uint8_t>& mode) {
  TicketProvider provider(printer_name);
  return Snapshot(provider.get(), mode);
}

PrinterDriverSettings UpdateAppPrinterSettings(
    const std::wstring& printer_name, const std::vector<uint8_t>& mode,
    const std::string& delta_ticket) {
  TicketProvider provider(printer_name);
  auto base = Ticket(provider.get(), mode);
  auto delta = Stream(delta_ticket);
  auto merged = Stream();
  BSTR message = nullptr;
  const HRESULT result = PTMergeAndValidatePrintTicket(
      provider.get(), base.Get(), delta.Get(), kPTJobScope, merged.Get(),
      &message);
  SysFreeString(message);
  Check(result, "PTMergeAndValidatePrintTicket");
  Check(merged->Seek({}, STREAM_SEEK_SET, nullptr), "Seek merged PrintTicket");
  ULONG size = 0;
  PDEVMODE converted = nullptr;
  message = nullptr;
  const HRESULT converted_result = PTConvertPrintTicketToDevMode(
      provider.get(), merged.Get(), kUserDefaultDevmode, kPTJobScope,
      &size, &converted, &message);
  SysFreeString(message);
  if (FAILED(converted_result)) {
    if (converted != nullptr) PTReleaseMemory(converted);
    Check(converted_result, "PTConvertPrintTicketToDevMode");
  }
  std::vector<uint8_t> bytes(size);
  if (size > 0) std::memcpy(bytes.data(), converted, size);
  PTReleaseMemory(converted);
  return Snapshot(provider.get(), bytes);
}

}  // namespace label_manager
