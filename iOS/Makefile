.PHONY: setup generate open clean

# Setup: install dependencies and generate Xcode project
setup:
	@echo "🌩️  Setting up StormCaster..."
	@which xcodegen > /dev/null 2>&1 || (echo "Installing XcodeGen..." && brew install xcodegen)
	@$(MAKE) generate

# Generate Xcode project from project.yml
generate:
	@echo "📐 Generating Xcode project..."
	xcodegen generate
	@echo "✅ StormCaster.xcodeproj generated."

# Open project in Xcode
open:
	@$(MAKE) generate
	open StormCaster.xcodeproj

# Clean build artifacts
clean:
	rm -rf StormCaster.xcodeproj
	rm -rf build/
	@echo "🧹 Cleaned."
