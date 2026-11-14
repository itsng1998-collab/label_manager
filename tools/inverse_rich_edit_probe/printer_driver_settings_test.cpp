// Uses only driver conversion and private PRN files; never prints to the device.
#include "../../windows/runner/label_bitmap_print_channel.cpp"
#include <flutter/standard_message_codec.h>

#include <iostream>
#include <stdexcept>

namespace {

void Require(bool condition, const char* message) {
  if (!condition) throw std::runtime_error(message);
}

EncodableMap Settings(const EncodableMap& args, const std::string& operation) {
  auto value = AppPrinterSettings(args, operation);
  const auto& map = std::get<EncodableMap>(value);
  if (!BoolArg(map, "ok", false)) {
    const auto* error = StringArg(map, "error");
    throw std::runtime_error(error == nullptr ? "Missing driver result" : *error);
  }
  Require(BoolArg(map, "supported", false), "Requires installed Godex G500 driver");
  return map;
}

std::vector<uint8_t> Defaults(const std::string& name) {
  auto wide = Utf8ToWide(name);
  HANDLE printer = nullptr;
  Require(OpenPrinterW(wide.data(), &printer, nullptr) != 0, "OpenPrinter failed");
  std::vector<uint8_t> mode;
  std::string source;
  const bool loaded = LoadPrinterPreferences(printer, wide, mode, source);
  ClosePrinter(printer);
  Require(loaded, "Cannot read defaults");
  return mode;
}

std::string Delta(int speed, int darkness) {
  const int percent = (darkness * 100 + 18) / 19;
  return
      "<psf:PrintTicket version=\"1\""
      " xmlns:psf=\"http://schemas.microsoft.com/windows/2003/08/printing/printschemaframework\""
      " xmlns:g=\"http://schemas.seagullscientific.com/print/seagull/driver/printer/gdx\""
      " xmlns:b=\"http://schemas.seagullscientific.com/print/seagull/driver/base\">"
      "<psf:Feature name=\"g:JobUsePrinterSpeedSettings\"><psf:Option name=\"g:OptNo\"/></psf:Feature>"
      "<psf:Feature name=\"g:JobPrintSpeed\"><psf:Option name=\"g:opt" +
      std::to_string(speed) + "\"/></psf:Feature>"
      "<psf:Feature name=\"g:JobUsePrinterDarknessSettings\"><psf:Option name=\"g:OptNo\"/></psf:Feature>"
      "<psf:ParameterInit name=\"g:JobDarknessLevel\"><psf:Value>" +
      std::to_string(darkness) + "</psf:Value></psf:ParameterInit>"
      "<psf:Feature name=\"b:JobCommonValueDefinitions\"><psf:Option name=\"b:strSeagullDriver\">"
      "<psf:ScoredProperty name=\"b:Ptxcn_PrintSpeed\"><psf:Value>" +
      std::to_string(speed / 1000.0) + " mms</psf:Value></psf:ScoredProperty>"
      "<psf:ScoredProperty name=\"b:Ptxcn_PrintDarkness\"><psf:Value>" +
      std::to_string(percent) + " pct</psf:Value></psf:ScoredProperty>"
      "</psf:Option></psf:Feature></psf:PrintTicket>";
}

void Verify(const EncodableMap& snapshot, int speed, int darkness) {
  const auto& ticket = *StringArg(snapshot, "ticket");
  Require(ticket.find("opt" + std::to_string(speed)) != std::string::npos,
          "Driver did not accept print speed");
  auto position = ticket.find("JobDarknessLevel");
  Require(position != std::string::npos, "Missing darkness");
  position = ticket.find("<psf:Value", position);
  Require(position != std::string::npos, "Missing darkness value");
  position = ticket.find('>', position);
  Require(std::stoi(ticket.substr(position + 1)) == darkness,
          "Driver did not accept exact darkness");
}

}  // namespace

int main(int argc, char** argv) {
  try {
    Require(argc == 2 || argc == 3, "Pass G500 queue name and optional capture path");
    const std::string printer_name = argv[1];
    const auto defaults = Defaults(printer_name);
    EncodableMap args{{EncodableValue("printerName"), EncodableValue(printer_name)}};
    auto snapshot = Settings(args, "getAppPrinterSettings");
    if (argc == 3) {
      Require(!std::filesystem::exists(argv[2]), "Capture file already exists");
      const auto capture =
          flutter::StandardMessageCodec::GetInstance().EncodeMessage(EncodableValue(snapshot));
      std::ofstream output(argv[2], std::ios::binary);
      output.write(reinterpret_cast<const char*>(capture->data()),
                   static_cast<std::streamsize>(capture->size()));
      Require(output.good(), "Cannot write capability capture");
    }
    auto media = snapshot;
    media[EncodableValue("printerName")] = EncodableValue(printer_name);
    media[EncodableValue("deltaTicket")] = EncodableValue(std::string(
        "<psf:PrintTicket version=\"1\""
        " xmlns:psf=\"http://schemas.microsoft.com/windows/2003/08/printing/printschemaframework\""
        " xmlns:g=\"http://schemas.seagullscientific.com/print/seagull/driver/printer/gdx\""
        " xmlns:b=\"http://schemas.seagullscientific.com/print/seagull/driver/base\">"
        "<psf:Feature name=\"g:JobUseCurrentPrinterSettings\"><psf:Option name=\"g:OptNo\"/></psf:Feature>"
        "<psf:ParameterInit name=\"g:JobLabelGap\"><psf:Value>4.25 mm</psf:Value></psf:ParameterInit>"
        "<psf:ParameterInit name=\"g:JobStartPosition\"><psf:Value>1.25 mm</psf:Value></psf:ParameterInit>"
        "<psf:ParameterInit name=\"g:JobStopPosition\"><psf:Value>-1.00 mm</psf:Value></psf:ParameterInit>"
        "<psf:Feature name=\"b:JobCommonValueDefinitions\"><psf:Option name=\"b:strSeagullDriver\">"
        "<psf:ScoredProperty name=\"b:Ptxcn_PrintSpeed\"><psf:Value>127 mms</psf:Value></psf:ScoredProperty>"
        "<psf:ScoredProperty name=\"b:Ptxcn_PrintDarkness\"><psf:Value>43 pct</psf:Value></psf:ScoredProperty>"
        "</psf:Option></psf:Feature>"
        "</psf:PrintTicket>"));
    snapshot = Settings(media, "updateAppPrinterSettings");
    const auto& media_ticket = *StringArg(snapshot, "ticket");
    for (const auto* expected : {"4.25 mm", "1.25 mm", "-1.00 mm"}) {
      Require(media_ticket.find(expected) != std::string::npos,
              "Driver did not accept paper measurement");
    }
    for (const int speed : {50800, 76200, 101600, 127000}) {
      for (int darkness = 0; darkness <= 19; ++darkness) {
        auto update = snapshot;
        update[EncodableValue("printerName")] = EncodableValue(printer_name);
        update[EncodableValue("deltaTicket")] = EncodableValue(Delta(speed, darkness));
        snapshot = Settings(update, "updateAppPrinterSettings");
        Verify(snapshot, speed, darkness);
      }
    }
    auto print_args = snapshot;
    print_args[EncodableValue("printerName")] = EncodableValue(printer_name);
    print_args[EncodableValue("documentName")] = EncodableValue("App settings file-only test");
    print_args[EncodableValue("legacyPrinterType")] = EncodableValue("godex");
    print_args[EncodableValue("sourceWidth")] = EncodableValue(1);
    print_args[EncodableValue("sourceHeight")] = EncodableValue(1);
    print_args[EncodableValue("pageWidthMm")] = EncodableValue(80.0);
    print_args[EncodableValue("pageHeightMm")] = EncodableValue(60.0);
    print_args[EncodableValue("bgra")] = EncodableValue(std::vector<uint8_t>{255,255,255,255});
    const auto rendered = RenderBitmapToPrn(print_args);
    const auto& result = std::get<EncodableMap>(rendered);
    Require(BoolArg(result, "ok", false), "File-only driver PRN generation failed");
    Require(StringArg(result, "diagnostics")->find("preferencesSource=appOnly") !=
                std::string::npos, "Driver ignored app DEVMODE");
    const auto& bytes = std::get<std::vector<uint8_t>>(result.at(EncodableValue("prnBytes")));
    const std::string prn(bytes.begin(), bytes.end());
    Require(prn.find("^S5") != std::string::npos, "PRN speed is not 5 in/sec");
    Require(prn.find("^H19") != std::string::npos, "PRN darkness is not 19");
    Require(Defaults(printer_name) == defaults, "Windows printer defaults changed");
    auto stale = snapshot;
    stale[EncodableValue("printerName")] = EncodableValue(printer_name);
    stale[EncodableValue("appDriverVersion")] = EncodableValue("invalid");
    const auto rejected = AppPrinterSettings(stale, "getAppPrinterSettings");
    Require(!BoolArg(std::get<EncodableMap>(rejected), "ok", true),
            "Stale driver settings were accepted");
    std::cout << "g500DriverSettings=PASS combinations=80 exactValues=true "
                 "prnSpeed=5 prnDarkness=19 defaultsUnchanged=true "
                 "physicalPrintSubmitted=false\n";
    return 0;
  } catch (const std::exception& error) {
    std::cerr << "g500DriverSettings=FAIL " << error.what() << "\n";
    return 1;
  }
}
