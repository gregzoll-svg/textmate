#import "Preferences.h"
#import "FilesPreferences.h"
#import "AppearancePreferences.h"
#import "ProjectsPreferences.h"
#import "BundlesPreferences.h"
#import "VariablesPreferences.h"
#import "TerminalPreferences.h"
#import "Keys.h"
#import <OakAppKit/OakTransitionViewController.h>

static NSString* const kMASPreferencesFrameTopLeftKey = @"MASPreferences Frame Top Left";
static NSString* const kMASPreferencesSelectedViewKey = @"MASPreferences Selected Identifier View";

// =============================
// = PreferencesViewController =
// =============================

@interface PreferencesViewController : OakTransitionViewController
@property (nonatomic) NSString* selectedViewIdentifier;
@end

@implementation PreferencesViewController
- (void)viewWillAppear
{
	NSString* viewIdentifier = [NSUserDefaults.standardUserDefaults stringForKey:kMASPreferencesSelectedViewKey];
	if([viewIdentifier isEqual:@"Files"])
		viewIdentifier = @"General";
	if(![self viewControllerForIdentifier:viewIdentifier])
		viewIdentifier = self.childViewControllers.firstObject.identifier;
	self.selectedViewIdentifier = viewIdentifier;
}

- (void)setSelectedViewIdentifier:(NSString*)viewIdentifier
{
	if(_selectedViewIdentifier == viewIdentifier || [_selectedViewIdentifier isEqual:viewIdentifier])
		return;

	NSViewController* oldViewController = [self viewControllerForIdentifier:_selectedViewIdentifier];
	if(oldViewController && ![oldViewController commitEditing])
	{
		self.view.window.toolbar.selectedItemIdentifier = oldViewController.identifier;
		return;
	}

	_selectedViewIdentifier = viewIdentifier;
	self.view.window.toolbar.selectedItemIdentifier = viewIdentifier;
	[NSUserDefaults.standardUserDefaults setObject:_selectedViewIdentifier forKey:kMASPreferencesSelectedViewKey];

	NSViewController* newViewController = [self viewControllerForIdentifier:viewIdentifier];
	self.title = newViewController.title ?: @"Settings";

	self.subview = newViewController.view;

	BOOL setNewFirstResponder = self.view.window.firstResponder == self.view.window;
	[self.view.window recalculateKeyViewLoop];
	NSView* newKeyView = newViewController.view.nextValidKeyView;
	if(setNewFirstResponder && newKeyView && [newKeyView isDescendantOf:newViewController.view])
		[self.view.window makeFirstResponder:newKeyView];
}

- (NSViewController <PreferencesPaneProtocol>*)viewControllerForIdentifier:(NSString*)viewIdentifier
{
	for(NSViewController <PreferencesPaneProtocol>* viewController in self.childViewControllers)
	{
		if([viewController.identifier isEqual:viewIdentifier])
			return viewController;
	}
	return nil;
}
@end

// ===============================
// = PreferencesWindowController =
// ===============================

@interface Preferences () <NSToolbarDelegate, NSWindowDelegate>
@property (nonatomic) PreferencesViewController* preferencesViewController;
@end

@implementation Preferences
+ (instancetype)sharedInstance
{
	static Preferences* sharedInstance = [self new];
	return sharedInstance;
}

- (instancetype)init
{
	PreferencesViewController* contentViewController = [[PreferencesViewController alloc] init];

	NSWindow* window = [NSPanel windowWithContentViewController:contentViewController];
	if(NSString* topLeft = [NSUserDefaults.standardUserDefaults stringForKey:kMASPreferencesFrameTopLeftKey])
		[window setFrameTopLeftPoint:NSPointFromString(topLeft)];

	if((self = [super initWithWindow:window]))
	{
		_preferencesViewController = contentViewController;

		NSArray<NSViewController <PreferencesPaneProtocol>*>* viewControllers = @[
			[[FilesPreferences alloc] init],
			[[AppearancePreferences alloc] init],
			[[BundlesPreferences alloc] init],
			[[ProjectsPreferences alloc] init],
			[[VariablesPreferences alloc] init],
			[[TerminalPreferences alloc] init]
		];

		for(NSViewController* viewController in viewControllers)
			[contentViewController addChildViewController:viewController];

		NSToolbar* toolbar = [[NSToolbar alloc] initWithIdentifier:@"Preferences"];
		toolbar.allowsUserCustomization = NO;
		toolbar.delegate                = self;

		BOOL hasToolbarImages = NO;
		for(NSViewController* viewController in viewControllers)
			hasToolbarImages = hasToolbarImages || [viewController respondsToSelector:@selector(toolbarItemImage)];
		toolbar.displayMode = hasToolbarImages ? NSToolbarDisplayModeIconAndLabel : NSToolbarDisplayModeLabelOnly;

		window.collectionBehavior = NSWindowCollectionBehaviorMoveToActiveSpace|NSWindowCollectionBehaviorFullScreenAuxiliary;
		window.delegate           = self;
		window.hidesOnDeactivate  = NO;
		window.toolbar            = toolbar;
		window.titleVisibility = NSWindowTitleVisible;
		window.titlebarAppearsTransparent = YES;
		window.backgroundColor = NSColor.windowBackgroundColor;
		window.opaque = YES;
		if(@available(macos 11.0, *))
		{
			window.toolbarStyle = NSWindowToolbarStylePreference;
			window.titlebarSeparatorStyle = NSTitlebarSeparatorStyleAutomatic;
		}

	}
	return self;
}

- (void)windowDidMove:(NSNotification*)aNotification
{
   [NSUserDefaults.standardUserDefaults setObject:NSStringFromPoint(NSMakePoint(NSMinX(self.window.frame), NSMaxY(self.window.frame))) forKey:kMASPreferencesFrameTopLeftKey];
}

- (void)selectViewAtRelativeOffset:(NSInteger)offset
{
	NSArray* identifiers = [self toolbarSelectableItemIdentifiers:self.window.toolbar];
	NSUInteger index = [identifiers indexOfObject:_preferencesViewController.selectedViewIdentifier];
	NSString* identifier;
	if(index != NSNotFound)
		identifier = identifiers[(index + identifiers.count + offset) % identifiers.count];
	else
		identifier = offset < 0 ? identifiers.lastObject : identifiers.firstObject;
	_preferencesViewController.selectedViewIdentifier = identifier;
}

- (void)selectNextTab:(id)sender     { [self selectViewAtRelativeOffset:+1]; }
- (void)selectPreviousTab:(id)sender { [self selectViewAtRelativeOffset:-1]; }

- (void)updateShowTabMenu:(NSMenu*)aMenu
{
	if(!self.isWindowLoaded || !self.window.isKeyWindow)
		return;

	NSString* const selectedIdentifier = _preferencesViewController.selectedViewIdentifier;

	int i = 0;
	for(NSViewController* viewController in _preferencesViewController.childViewControllers)
	{
		NSMenuItem* item = [aMenu addItemWithTitle:viewController.title action:@selector(takeSelectedViewControllerIdentifierFrom:) keyEquivalent:i < 9 ? [NSString stringWithFormat:@"%c", '1' + i] : @""];
		item.representedObject = viewController.identifier;
		item.target = self;
		if([viewController.identifier isEqual:selectedIdentifier])
			item.state = NSControlStateValueOn;
		++i;
	}
}

- (void)takeSelectedViewControllerIdentifierFrom:(id)sender
{
	NSString* identifier = nil;
	if([sender respondsToSelector:@selector(itemIdentifier)])
		identifier = [sender itemIdentifier];
	else if([sender respondsToSelector:@selector(representedObject)])
		identifier = [sender representedObject];
	_preferencesViewController.selectedViewIdentifier = identifier;
}

- (NSColor*)settingsColorForIdentifier:(NSUserInterfaceItemIdentifier)identifier
{
	NSColor* terminalColor = NSColor.systemPurpleColor;
	if(@available(macos 10.15, *))
		terminalColor = NSColor.systemIndigoColor;
	NSDictionary<NSString*, NSColor*>* colors = @{
		@"Appearance": NSColor.systemPurpleColor,
		@"Bundles":    NSColor.systemOrangeColor,
		@"General":    NSColor.systemBlueColor,
		@"Projects":   NSColor.systemTealColor,
		@"Variables":  NSColor.systemGreenColor,
		@"Terminal":   terminalColor,
	};
	NSColor* fallback = NSColor.selectedControlColor;
	if(@available(macos 10.14, *))
		fallback = NSColor.controlAccentColor;
	return colors[identifier] ?: fallback;
}

// ====================
// = Toolbar Delegate =
// ====================

- (NSImage*)settingsIconForIdentifier:(NSUserInterfaceItemIdentifier)identifier fallback:(NSImage*)fallback
{
	if(@available(macos 11.0, *))
	{
		NSDictionary<NSString*, NSString*>* symbols = @{
			@"Appearance":      @"paintpalette",
			@"Bundles":         @"shippingbox",
			@"General":         @"gearshape",
			@"Projects":        @"folder",
			@"Variables":       @"list.bullet.rectangle",
			@"Terminal":        @"terminal",
		};
		if(NSString* symbolName = symbols[identifier])
		{
			NSImage* image = [NSImage imageWithSystemSymbolName:symbolName accessibilityDescription:identifier];
			if(image)
			{
				NSImageSymbolConfiguration* configuration = [NSImageSymbolConfiguration configurationWithPointSize:22 weight:NSFontWeightRegular];
				if(@available(macos 12.0, *))
				{
					NSColor* iconColor = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ? NSColor.labelColor : [self settingsColorForIdentifier:identifier];
					configuration = [configuration configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithHierarchicalColor:iconColor]];
				}
				return [image imageWithSymbolConfiguration:configuration];
			}
		}
	}
	return fallback;
}

- (NSToolbarItem*)toolbar:(NSToolbar*)toolbar itemForItemIdentifier:(NSToolbarItemIdentifier)itemIdentifier willBeInsertedIntoToolbar:(BOOL)flag
{
	NSToolbarItem* res = [[NSToolbarItem alloc] initWithItemIdentifier:itemIdentifier];
	res.action = @selector(takeSelectedViewControllerIdentifierFrom:);
	res.target = self;

	if(NSViewController <PreferencesPaneProtocol>* viewController = [_preferencesViewController viewControllerForIdentifier:itemIdentifier])
	{
		res.label = viewController.title;
		if([viewController respondsToSelector:@selector(toolbarItemImage)])
			res.image = [self settingsIconForIdentifier:itemIdentifier fallback:viewController.toolbarItemImage];
	}

	return res;
}

- (NSArray<NSToolbarItemIdentifier>*)toolbarAllowedItemIdentifiers:(NSToolbar*)toolbar
{
	NSMutableArray* res = [NSMutableArray array];
	for(NSViewController* viewController in _preferencesViewController.childViewControllers)
	{
		if(viewController.identifier)
			[res addObject:viewController.identifier];
	}
	return res;
}

- (NSArray<NSToolbarItemIdentifier>*)toolbarDefaultItemIdentifiers:(NSToolbar*)toolbar
{
	return [self toolbarAllowedItemIdentifiers:toolbar];
}

- (NSArray<NSToolbarItemIdentifier>*)toolbarSelectableItemIdentifiers:(NSToolbar*)toolbar
{
	return [self toolbarAllowedItemIdentifiers:toolbar];
}
@end
