import React, { forwardRef, useRef, useCallback, useState } from 'react';
import {
  ScrollView,
  ScrollViewProps,
  KeyboardAvoidingView,
  Platform,
  StyleSheet,
  View,
  TextInput,
  LayoutChangeEvent,
  NativeScrollEvent,
  NativeSyntheticEvent,
} from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { useKeyboardAwareScrollView } from '../hooks/useKeyboardAwareScrollView';
import { useTheme } from '../contexts/ThemeContext';
import { Spacing } from '../styles/theme';

interface KeyboardAwareScrollViewProps extends ScrollViewProps {
  children: React.ReactNode;
  extraScrollHeight?: number;
  enableOnAndroid?: boolean;
  keyboardVerticalOffset?: number;
  disableKeyboardAvoidingView?: boolean;
  /**
   * Pinned below the scroll view, above the safe area and the keyboard, for a
   * screen's primary action. The form scrolls behind it; a hairline appears
   * on its top edge only while there is more content underneath.
   */
  footer?: React.ReactNode;
}

const KeyboardAwareScrollView = forwardRef<ScrollView, KeyboardAwareScrollViewProps>(
  (
    {
      children,
      extraScrollHeight = 50,
      enableOnAndroid = true,
      keyboardVerticalOffset = Platform.OS === 'ios' ? 100 : 0,
      disableKeyboardAvoidingView = false,
      footer,
      style,
      contentContainerStyle,
      onScroll,
      onContentSizeChange,
      onLayout,
      ...scrollViewProps
    },
    ref
  ) => {
    const { theme } = useTheme();
    const insets = useSafeAreaInsets();
    const footerHeightRef = useRef(0);
    const {
      scrollViewRef,
      handleInputFocus,
      handleInputBlur,
      handleScroll,
      keyboardVisible,
    } = useKeyboardAwareScrollView({
      extraScrollHeight,
      enableOnAndroid,
      bottomObstructionRef: footerHeightRef,
    });

    // Whether some of the form is hidden below the visible area, i.e.
    // scrolling under the footer. Drives the footer's top divider.
    const metrics = useRef({ offset: 0, content: 0, viewport: 0 });
    const [contentBelow, setContentBelow] = useState(false);
    const updateContentBelow = useCallback(() => {
      if (!footer) return;
      const { offset, content, viewport } = metrics.current;
      const below = content - viewport - offset > 1;
      setContentBelow((prev) => (prev === below ? prev : below));
    }, [footer]);

    const onScrollCombined = useCallback(
      (event: NativeSyntheticEvent<NativeScrollEvent>) => {
        handleScroll(event);
        metrics.current.offset = event.nativeEvent.contentOffset.y;
        updateContentBelow();
        onScroll?.(event);
      },
      [handleScroll, updateContentBelow, onScroll]
    );

    const onContentSizeChangeCombined = useCallback(
      (width: number, height: number) => {
        metrics.current.content = height;
        updateContentBelow();
        onContentSizeChange?.(width, height);
      },
      [updateContentBelow, onContentSizeChange]
    );

    const onLayoutCombined = useCallback(
      (event: LayoutChangeEvent) => {
        metrics.current.viewport = event.nativeEvent.layout.height;
        updateContentBelow();
        onLayout?.(event);
      },
      [updateContentBelow, onLayout]
    );

    // Create a map to store TextInput refs
    const inputRefs = useRef<Map<string, TextInput>>(new Map());
    let inputCounter = useRef(0);

    const registerInput = useCallback((input: TextInput, inputId: string) => {
      if (input) {
        inputRefs.current.set(inputId, input);
      }
    }, []);

    const unregisterInput = useCallback((inputId: string) => {
      inputRefs.current.delete(inputId);
    }, []);

    // Clone children to add focus handlers
    const enhancedChildren = React.Children.map(children, (child) => {
      return enhanceInputs(child, handleInputFocus, handleInputBlur, registerInput, unregisterInput, inputCounter);
    });

    const scrollViewContent = (
      <ScrollView
        ref={ref || scrollViewRef}
        style={[styles.scrollView, style]}
        contentContainerStyle={[
          styles.contentContainer,
          footer ? styles.contentContainerWithFooter : null,
          contentContainerStyle,
        ]}
        keyboardShouldPersistTaps="handled"
        showsVerticalScrollIndicator={false}
        onScroll={onScrollCombined}
        onContentSizeChange={onContentSizeChangeCombined}
        onLayout={onLayoutCombined}
        scrollEventThrottle={16}
        {...scrollViewProps}
      >
        {enhancedChildren}
      </ScrollView>
    );

    const footerContent = footer ? (
      <View
        onLayout={(event) => {
          footerHeightRef.current = event.nativeEvent.layout.height;
        }}
        style={[
          styles.footer,
          {
            backgroundColor: theme.colors.background,
            borderTopColor: contentBelow ? theme.colors.border : 'transparent',
            // The keyboard covers the home indicator, so the inset only
            // applies while it is closed.
            paddingBottom:
              Spacing.sm + 4 + (keyboardVisible ? 0 : insets.bottom),
          },
        ]}
      >
        {footer}
      </View>
    ) : null;

    if (disableKeyboardAvoidingView) {
      return footer ? (
        <View style={styles.container}>
          {scrollViewContent}
          {footerContent}
        </View>
      ) : (
        scrollViewContent
      );
    }

    return (
      <KeyboardAvoidingView
        style={styles.container}
        behavior={Platform.OS === 'ios' ? 'padding' : 'height'}
        keyboardVerticalOffset={keyboardVerticalOffset}
      >
        {scrollViewContent}
        {footerContent}
      </KeyboardAvoidingView>
    );
  }
);

// Helper function to recursively enhance TextInput components
function enhanceInputs(
  element: React.ReactNode,
  onFocus: (input: TextInput) => void,
  onBlur: () => void,
  registerInput: (input: TextInput, inputId: string) => void,
  unregisterInput: (inputId: string) => void,
  inputCounter: React.MutableRefObject<number>
): React.ReactNode {
  if (!React.isValidElement(element)) {
    return element;
  }

  const el = element as React.ReactElement<any> & {
    ref?: React.Ref<TextInput> | ((input: TextInput | null) => void);
  };

  // Check if it's a TextInput by checking the displayName or component type
  const isTextInput = el.type === TextInput || 
                     (el.type as any)?.displayName === 'TextInput' ||
                     (el.type as any)?.name === 'TextInput';

  if (isTextInput) {
    const inputId = `input_${inputCounter.current++}`;
    
    return React.cloneElement(el, {
      ref: (input: TextInput) => {
        if (input) {
          registerInput(input, inputId);
        } else {
          unregisterInput(inputId);
        }
        // Call original ref if it exists
        if (el.ref) {
          if (typeof el.ref === 'function') {
            el.ref(input);
          } else {
            (el.ref as React.MutableRefObject<TextInput>).current = input;
          }
        }
      },
      onFocus: (e: any) => {
        // Call original onFocus if it exists
        if (el.props.onFocus) {
          el.props.onFocus(e);
        }
        // Get the TextInput reference and pass it to our handler
        const input = e.target as TextInput;
        if (input) {
          onFocus(input);
        }
      },
      onBlur: (e: any) => {
        // Call original onBlur if it exists
        if (el.props.onBlur) {
          el.props.onBlur(e);
        }
        // Add our blur handling
        onBlur();
      },
    });
  }

  // If it has children, recursively enhance them
  if (el.props?.children) {
    const enhancedChildren = React.Children.map(
      el.props.children,
      (child) => enhanceInputs(child, onFocus, onBlur, registerInput, unregisterInput, inputCounter)
    );

    return React.cloneElement(el, {
      ...el.props,
      children: enhancedChildren,
    });
  }

  return element;
}

const styles = StyleSheet.create({
  container: {
    flex: 1,
  },
  scrollView: {
    flex: 1,
  },
  contentContainer: {
    flexGrow: 1,
    paddingBottom: 40, // Extra bottom padding for keyboard
  },
  // The footer already sits below the content, so only a little breathing
  // room is needed before it.
  contentContainerWithFooter: {
    paddingBottom: 0,
  },
  footer: {
    paddingHorizontal: Spacing.lg,
    paddingTop: Spacing.sm + 4,
    borderTopWidth: StyleSheet.hairlineWidth,
  },
});

KeyboardAwareScrollView.displayName = 'KeyboardAwareScrollView';

export default KeyboardAwareScrollView;