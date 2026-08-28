#import "AppearancePreferences.h"
#import <OakAppKit/OakUIConstructionFunctions.h>
#import <OakFoundation/NSString Additions.h>
#import <theme/OakTheme.h>
#import <bundles/bundles.h>
#import <BundlesManager/BundlesManager.h>
#import <plist/plist.h>
#import <text/ctype.h>
#import <text/parse.h>
#import <ns/ns.h>

static NSColor* ThemeSeparatorColor ()
{
	if(@available(macos 10.14, *))
		return NSColor.separatorColor;
	return NSColor.gridColor;
}

static NSString* ThemeString (id value, NSString* fallback)
{
	return [value isKindOfClass:NSString.class] ? value : fallback;
}

static NSColor* ThemeColor (id value, NSColor* fallback)
{
	return [value isKindOfClass:NSColor.class] ? value : fallback;
}

@interface ThemeSwatchView : NSView
@property (nonatomic) NSColor* foregroundColor;
@property (nonatomic) NSColor* backgroundColor;
@end

@implementation ThemeSwatchView
- (void)drawRect:(NSRect)dirtyRect
{
	NSRect bounds = NSInsetRect(self.bounds, 1, 1);
	[self.backgroundColor setFill];
	[[NSBezierPath bezierPathWithRoundedRect:bounds xRadius:3 yRadius:3] fill];
	[self.foregroundColor setFill];
	[[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(bounds, 6, 5) xRadius:1 yRadius:1] fill];
	[ThemeSeparatorColor() setStroke];
	[[NSBezierPath bezierPathWithRoundedRect:bounds xRadius:3 yRadius:3] stroke];
}
@end

@interface ThemePreviewView : NSView
@property (nonatomic) NSDictionary* theme;
@end

@implementation ThemePreviewView
- (BOOL)isFlipped { return YES; }
- (void)setTheme:(NSDictionary*)theme { _theme = theme; [self setNeedsDisplay:YES]; }
- (void)drawRect:(NSRect)dirtyRect
{
	NSRect bounds = NSInsetRect(self.bounds, 1, 1);
	NSColor* background = ThemeColor(self.theme[@"background"], NSColor.textBackgroundColor);
	NSColor* foreground = ThemeColor(self.theme[@"foreground"], NSColor.textColor);
	[background setFill];
	[[NSBezierPath bezierPathWithRoundedRect:bounds xRadius:10 yRadius:10] fill];

	NSFont* font = [NSFont userFixedPitchFontOfSize:12];
	if(@available(macos 10.15, *))
		font = [NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightRegular];
	NSDictionary* base = @{ NSFontAttributeName: font, NSForegroundColorAttributeName: foreground };
	NSDictionary* muted = @{ NSFontAttributeName: font, NSForegroundColorAttributeName: [foreground colorWithAlphaComponent:0.62] };
	[@"// Theme preview" drawAtPoint:NSMakePoint(16, 14) withAttributes:muted];
	[@"let editor = \"TextMate\"" drawAtPoint:NSMakePoint(16, 36) withAttributes:base];
	[@"print(\"Hello, world!\")" drawAtPoint:NSMakePoint(16, 58) withAttributes:base];
	[ThemeSeparatorColor() setStroke];
	[[NSBezierPath bezierPathWithRoundedRect:bounds xRadius:10 yRadius:10] stroke];
}
@end

@interface AppearancePreferences () <NSTableViewDataSource, NSTableViewDelegate>
@property (nonatomic) NSArray<NSDictionary*>* allThemes;
@property (nonatomic) NSArray<NSDictionary*>* lightThemes;
@property (nonatomic) NSArray<NSDictionary*>* darkThemes;
@property (nonatomic) NSTableView* themesTable;
@property (nonatomic) NSSegmentedControl* appearanceControl;
@property (nonatomic) ThemePreviewView* themePreview;
@property (nonatomic) NSTextField* themeName;
@property (nonatomic) NSTextField* themeDescription;
@property (nonatomic) NSButton* applyThemeButton;
@end

@implementation AppearancePreferences
- (id)init
{
	return [super initWithNibName:nil label:@"Appearance" image:[NSImage imageNamed:NSImageNameColorPanel]];
}

- (void)refreshThemeCollections
{
	self.lightThemes = [self themesForDarkAppearance:NO];
	self.darkThemes = [self themesForDarkAppearance:YES];
	NSMutableDictionary<NSString*, NSDictionary*>* uniqueThemes = [NSMutableDictionary dictionary];
	for(NSDictionary* theme in [self.lightThemes arrayByAddingObjectsFromArray:self.darkThemes])
	{
		NSString* key = ThemeString(theme[@"uuid"], ThemeString(theme[@"name"], @""));
		if(key.length)
			uniqueThemes[key] = theme;
	}
	self.allThemes = [uniqueThemes.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary* lhs, NSDictionary* rhs) {
		return [ThemeString(lhs[@"name"], @"") localizedCaseInsensitiveCompare:ThemeString(rhs[@"name"], @"")];
	}];
}

- (NSArray<NSDictionary*>*)themesForDarkAppearance:(BOOL)darkAppearance
{
	std::multimap<std::string, bundles::item_ptr, text::less_t> ordered;
	for(auto const& item : bundles::query(bundles::kFieldAny, NULL_STR, scope::wildcard, bundles::kItemTypeTheme))
	{
		if(item->hidden_from_user())
			continue;
		auto semanticClass = text::split(item->value_for_field(bundles::kFieldSemanticClass), ".");
		std::string themeClass = semanticClass.size() > 2 && semanticClass.front() == "theme" ? semanticClass[1] : "other";
		if((darkAppearance && themeClass == "light") || (!darkAppearance && themeClass == "dark"))
			continue;
		ordered.emplace(item->name(), item);
	}

	NSMutableArray* result = [NSMutableArray array];
	for(auto const& pair : ordered)
	{
		OakTheme* theme = [[OakTheme alloc] initWithBundleItem:pair.second];
		auto semanticClass = text::split(pair.second->value_for_field(bundles::kFieldSemanticClass), ".");
		std::string themeClass = semanticClass.size() > 2 && semanticClass.front() == "theme" ? semanticClass[1] : "other";
		NSString* name = [NSString stringWithCxxString:pair.first];
		NSString* uuid = [NSString stringWithCxxString:pair.second->uuid()];
		std::string description;
		plist::get_key_path(pair.second->plist(), "description", description);
		if(description.empty() && pair.second->bundle())
			description = "Included with the " + pair.second->bundle()->name() + " bundle.";
		[result addObject:@{
			@"name": ThemeString(name, @"Untitled Theme"),
			@"uuid": ThemeString(uuid, @""),
			@"appearance": [NSString stringWithCxxString:themeClass],
			@"foreground": theme.foregroundColor ?: NSColor.textColor,
			@"background": theme.backgroundColor ?: NSColor.textBackgroundColor,
			@"description": description.empty() ? @"A TextMate editor color theme." : [NSString stringWithCxxString:description],
		}];
	}
	return [result sortedArrayUsingComparator:^NSComparisonResult(NSDictionary* lhs, NSDictionary* rhs) {
		return [ThemeString(lhs[@"name"], @"") localizedCaseInsensitiveCompare:ThemeString(rhs[@"name"], @"")];
	}];
}

- (NSString*)defaultsKeyForCurrentAppearanceInTable:(NSTableView*)table
{
	if([table.identifier isEqual:@"dark"])
		return @"darkModeThemeUUID";
	if([table.identifier isEqual:@"all"])
	{
		if(@available(macos 10.14, *))
		{
			NSString* match = [self.view.effectiveAppearance bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]];
			if([match isEqual:NSAppearanceNameDarkAqua])
				return @"darkModeThemeUUID";
		}
	}
	return @"universalThemeUUID";
}

- (NSString*)defaultsKeyForTheme:(NSDictionary*)theme inTable:(NSTableView*)table
{
	if([table.identifier isEqual:@"dark"] || ([table.identifier isEqual:@"all"] && [ThemeString(theme[@"appearance"], @"") isEqual:@"dark"]))
		return @"darkModeThemeUUID";
	return @"universalThemeUUID";
}

- (NSScrollView*)themeListWithIdentifier:(NSString*)identifier
{
	NSTableView* table = [[NSTableView alloc] init];
	table.identifier = identifier;
	table.headerView = nil;
	table.rowHeight = 34;
	table.delegate = self;
	table.dataSource = self;
	table.allowsEmptySelection = NO;
	if(@available(macos 11.0, *))
		table.style = NSTableViewStyleSourceList;
	table.backgroundColor = NSColor.clearColor;
	[table addTableColumn:[[NSTableColumn alloc] initWithIdentifier:@"theme"]];

	NSScrollView* scrollView = [[NSScrollView alloc] init];
	scrollView.documentView = table;
	scrollView.hasVerticalScroller = YES;
	scrollView.borderType = NSBezelBorder;
	scrollView.drawsBackground = NO;
	[scrollView.heightAnchor constraintEqualToConstant:230].active = YES;
	[scrollView.widthAnchor constraintGreaterThanOrEqualToConstant:210].active = YES;
	return scrollView;
}

- (void)takeAppearanceFrom:(NSSegmentedControl*)sender
{
	NSArray* values = @[ NSNull.null, @"light", @"dark" ];
	id value = values[sender.selectedSegment];
	if(value == NSNull.null)
		[NSUserDefaults.standardUserDefaults removeObjectForKey:@"themeAppearance"];
	else
		[NSUserDefaults.standardUserDefaults setObject:value forKey:@"themeAppearance"];
	self.themesTable.identifier = sender.selectedSegment == 0 ? @"all" : sender.selectedSegment == 2 ? @"dark" : @"light";
	[self.themesTable reloadData];
	NSString* defaultsKey = [self defaultsKeyForCurrentAppearanceInTable:self.themesTable];
	[self selectSavedThemeInTable:self.themesTable themes:[self themesForTable:self.themesTable] defaultsKey:defaultsKey];
	if(self.themesTable.selectedRow < 0 && self.themesTable.numberOfRows)
		[self.themesTable selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
	[self showThemeAtRow:self.themesTable.selectedRow inTable:self.themesTable];
}

- (void)loadView
{
	[self refreshThemeCollections];

	NSSegmentedControl* appearance = [NSSegmentedControl segmentedControlWithLabels:@[ @"Automatic", @"Light", @"Dark" ] trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(takeAppearanceFrom:)];
	self.appearanceControl = appearance;
	NSString* savedAppearance = [NSUserDefaults.standardUserDefaults stringForKey:@"themeAppearance"];
	appearance.selectedSegment = [savedAppearance isEqual:@"light"] ? 1 : [savedAppearance isEqual:@"dark"] ? 2 : 0;

	NSScrollView* themeList = [self themeListWithIdentifier:appearance.selectedSegment == 0 ? @"all" : appearance.selectedSegment == 2 ? @"dark" : @"light"];
	self.themesTable = (NSTableView*)themeList.documentView;
	[themeList.widthAnchor constraintEqualToConstant:290].active = YES;
	[themeList.heightAnchor constraintGreaterThanOrEqualToConstant:440].active = YES;
	self.themePreview = [[ThemePreviewView alloc] init];
	[self.themePreview.heightAnchor constraintEqualToConstant:112].active = YES;
	self.themeName = [NSTextField labelWithString:@""];
	self.themeName.font = [NSFont systemFontOfSize:15 weight:NSFontWeightSemibold];
	self.themeDescription = [NSTextField wrappingLabelWithString:@""];
	self.themeDescription.textColor = NSColor.secondaryLabelColor;
	self.themeDescription.maximumNumberOfLines = 2;
	self.applyThemeButton = [NSButton buttonWithTitle:@"Apply" target:self action:@selector(applySelectedTheme:)];
	self.applyThemeButton.alignment = NSTextAlignmentCenter;
	[self.applyThemeButton.widthAnchor constraintGreaterThanOrEqualToConstant:84].active = YES;
	self.applyThemeButton.keyEquivalent = @"\r";
	self.applyThemeButton.enabled = NO;

	NSButton* installTheme = [NSButton buttonWithTitle:@"Install Theme…" target:self action:@selector(installTheme:)];
	NSStackView* modeRow = [NSStackView stackViewWithViews:@[ OakCreateLabel(@"Editor appearance:"), appearance ]];
	modeRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
	modeRow.spacing = 10;
	NSStackView* details = [NSStackView stackViewWithViews:@[ modeRow, self.themePreview, self.themeName, self.themeDescription, self.applyThemeButton ]];
	details.orientation = NSUserInterfaceLayoutOrientationVertical;
	details.alignment = NSLayoutAttributeLeading;
	details.spacing = 12;
	[self.themePreview.widthAnchor constraintEqualToAnchor:details.widthAnchor].active = YES;
	[details.widthAnchor constraintGreaterThanOrEqualToConstant:520].active = YES;

	NSStackView* sidebar = [NSStackView stackViewWithViews:@[ themeList, installTheme ]];
	sidebar.orientation = NSUserInterfaceLayoutOrientationVertical;
	sidebar.alignment = NSLayoutAttributeLeading;
	sidebar.spacing = 8;
	NSStackView* content = [NSStackView stackViewWithViews:@[ sidebar, details ]];
	content.orientation = NSUserInterfaceLayoutOrientationHorizontal;
	content.alignment = NSLayoutAttributeTop;
	content.spacing = 24;
	content.edgeInsets = NSEdgeInsetsMake(22, 24, 22, 24);
	self.view = content;

	NSString* defaultsKey = [self defaultsKeyForCurrentAppearanceInTable:self.themesTable];
	[self selectSavedThemeInTable:self.themesTable themes:[self themesForTable:self.themesTable] defaultsKey:defaultsKey];
	if(self.themesTable.selectedRow < 0 && self.themesTable.numberOfRows)
		[self.themesTable selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
	[self showThemeAtRow:self.themesTable.selectedRow inTable:self.themesTable];
}

- (void)installTheme:(id)sender
{
	NSOpenPanel* panel = NSOpenPanel.openPanel;
	panel.message = @"Choose one or more TextMate themes to install.";
	panel.allowedFileTypes = @[ @"tmTheme", @"tmDelta", @"plist" ];
	panel.allowsMultipleSelection = YES;
	[panel beginSheetModalForWindow:self.view.window completionHandler:^(NSModalResponse response) {
		if(response != NSModalResponseOK)
			return;
		NSString* selectedUUID = ThemeString([self themeAtRow:self.themesTable.selectedRow inTable:self.themesTable][@"uuid"], @"");
		[BundlesManager.sharedInstance installBundleItemsAtPaths:[panel.URLs valueForKey:@"path"]];
		[self refreshThemeCollections];
		[self.themesTable reloadData];
		NSArray* themes = [self themesForTable:self.themesTable];
		NSUInteger index = [themes indexOfObjectPassingTest:^BOOL(NSDictionary* theme, NSUInteger idx, BOOL* stop) {
			return [ThemeString(theme[@"uuid"], @"") isEqual:selectedUUID];
		}];
		if(index != NSNotFound)
			[self.themesTable selectRowIndexes:[NSIndexSet indexSetWithIndex:index] byExtendingSelection:NO];
		else
			[self selectSavedThemeInTable:self.themesTable themes:themes defaultsKey:[self defaultsKeyForCurrentAppearanceInTable:self.themesTable]];
		[self showThemeAtRow:self.themesTable.selectedRow inTable:self.themesTable];
	}];
}

- (void)selectSavedThemeInTable:(NSTableView*)table themes:(NSArray<NSDictionary*>*)themes defaultsKey:(NSString*)defaultsKey
{
	NSString* selectedUUID = [NSUserDefaults.standardUserDefaults stringForKey:defaultsKey];
	NSUInteger index = [themes indexOfObjectPassingTest:^BOOL(NSDictionary* theme, NSUInteger idx, BOOL* stop) {
		return [theme[@"uuid"] isEqual:selectedUUID];
	}];
	if(index != NSNotFound)
	{
		[table selectRowIndexes:[NSIndexSet indexSetWithIndex:index] byExtendingSelection:NO];
		[table scrollRowToVisible:index];
	}
}

- (NSArray<NSDictionary*>*)themesForTable:(NSTableView*)table
{
	if([table.identifier isEqual:@"all"])
		return self.allThemes ?: @[];
	return [table.identifier isEqual:@"dark"] ? self.darkThemes ?: @[] : self.lightThemes ?: @[];
}

- (NSDictionary*)themeAtRow:(NSInteger)row inTable:(NSTableView*)table
{
	NSArray* themes = [self themesForTable:table];
	if(row < 0 || row >= (NSInteger)themes.count)
		return nil;
	id theme = themes[row];
	return [theme isKindOfClass:NSDictionary.class] ? theme : nil;
}

- (NSInteger)numberOfRowsInTableView:(NSTableView*)tableView
{
	return [self themesForTable:tableView].count;
}

- (NSView*)tableView:(NSTableView*)tableView viewForTableColumn:(NSTableColumn*)tableColumn row:(NSInteger)row
{
	NSDictionary* theme = [self themeAtRow:row inTable:tableView];
	if(!theme)
		return nil;
	NSTableCellView* cell = [[NSTableCellView alloc] init];
	ThemeSwatchView* swatch = [[ThemeSwatchView alloc] init];
	swatch.translatesAutoresizingMaskIntoConstraints = NO;
	swatch.foregroundColor = ThemeColor(theme[@"foreground"], NSColor.textColor);
	swatch.backgroundColor = ThemeColor(theme[@"background"], NSColor.textBackgroundColor);
	NSTextField* label = OakCreateLabel(ThemeString(theme[@"name"], @"Untitled Theme"));
	label.translatesAutoresizingMaskIntoConstraints = NO;
	[cell addSubview:swatch];
	[cell addSubview:label];
	[NSLayoutConstraint activateConstraints:@[
		[swatch.leadingAnchor constraintEqualToAnchor:cell.leadingAnchor constant:6],
		[swatch.centerYAnchor constraintEqualToAnchor:cell.centerYAnchor],
		[swatch.widthAnchor constraintEqualToConstant:38],
		[swatch.heightAnchor constraintEqualToConstant:24],
		[label.leadingAnchor constraintEqualToAnchor:swatch.trailingAnchor constant:8],
		[label.centerYAnchor constraintEqualToAnchor:cell.centerYAnchor],
		[label.trailingAnchor constraintLessThanOrEqualToAnchor:cell.trailingAnchor constant:-6],
	]];
	return cell;
}

- (void)tableViewSelectionDidChange:(NSNotification*)notification
{
	NSTableView* table = notification.object;
	NSDictionary* theme = [self themeAtRow:table.selectedRow inTable:table];
	if(!theme)
		return;
	[self showThemeAtRow:table.selectedRow inTable:table];
}

- (void)applySelectedTheme:(id)sender
{
	NSDictionary* theme = [self themeAtRow:self.themesTable.selectedRow inTable:self.themesTable];
	NSString* uuid = ThemeString(theme[@"uuid"], @"");
	if(!uuid.length)
		return;
	NSString* defaultsKey = [self defaultsKeyForTheme:theme inTable:self.themesTable];
	[NSUserDefaults.standardUserDefaults setObject:uuid forKey:defaultsKey];
	self.applyThemeButton.enabled = NO;
}

- (void)showThemeAtRow:(NSInteger)row inTable:(NSTableView*)table
{
	NSDictionary* theme = [self themeAtRow:row inTable:table];
	if(!theme)
		return;
	self.themePreview.theme = theme;
	self.themeName.stringValue = ThemeString(theme[@"name"], @"Untitled Theme");
	self.themeDescription.stringValue = ThemeString(theme[@"description"], @"A TextMate editor color theme.");
	NSString* defaultsKey = [self defaultsKeyForTheme:theme inTable:table];
	NSString* savedUUID = [NSUserDefaults.standardUserDefaults stringForKey:defaultsKey];
	self.applyThemeButton.enabled = ![ThemeString(theme[@"uuid"], @"") isEqual:savedUUID];
}
@end
