import { PendingOperation, RefusedChange } from '../../domain/models/PendingChange';

/**
 * Lists the changes the server refused, with the choice to send them again or to give them up.
 */
@Component
export struct RefusedChangesCard {
  @Prop changes: RefusedChange[] = [];
  onResend: () => void = () => {};
  onDiscard: () => void = () => {};

  private textOf(change: RefusedChange): Resource {
    const name = `${change.user.firstName} ${change.user.lastName}`;
    switch (change.operation) {
      case PendingOperation.CREATE:
        return $r('app.string.refused_create', name, change.reason);
      case PendingOperation.DELETE:
        return $r('app.string.refused_delete', name, change.reason);
      default:
        return $r('app.string.refused_update', name, change.reason);
    }
  }

  build() {
    Column() {
      Text($r('app.string.refused_title'))
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor('#991B1B')

      Text($r('app.string.refused_hint'))
        .fontSize(12)
        .fontColor('#991B1B')
        .margin({ top: 2, bottom: 4 })

      ForEach(this.changes, (change: RefusedChange) => {
        Text(this.textOf(change))
          .fontSize(13)
          .fontColor('#1F2937')
          .margin({ top: 2 })
      }, (change: RefusedChange): string => `${change.user.id}_${change.user.version}`)

      Row() {
        Button($r('app.string.refused_resend'))
          .fontSize(13)
          .height(36)
          .onClick(() => this.onResend())

        Button($r('app.string.refused_discard'))
          .fontSize(13)
          .height(36)
          .fontColor('#991B1B')
          .backgroundColor('#FFFFFF')
          .margin({ left: 12 })
          .onClick(() => this.onDiscard())
      }
      .margin({ top: 8 })
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
    .backgroundColor('#FEE2E2')
  }
}
