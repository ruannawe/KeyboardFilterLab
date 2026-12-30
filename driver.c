#include <ntddk.h>
#include <kbdmou.h>
#include <ntddkbd.h>

#include "trace.h"
#include "driver.tmh"

DRIVER_INITIALIZE DriverEntry;

typedef struct _FILTER_DEVICE_CONTEXT {
    PDEVICE_OBJECT LowerDevice;
    IO_REMOVE_LOCK RemoveLock;
    KSPIN_LOCK ConnectLock;
    CONNECT_DATA UpperConnectData;
    BOOLEAN Connected;
} FILTER_DEVICE_CONTEXT, *PFILTER_DEVICE_CONTEXT;

static NTSTATUS
KbFilterAddDevice(
    _In_ PDRIVER_OBJECT DriverObject,
    _In_ PDEVICE_OBJECT PhysicalDeviceObject
    );

static VOID
KbFilterUnload(
    _In_ PDRIVER_OBJECT DriverObject
    );

static NTSTATUS
KbFilterDispatchPnp(
    _In_ PDEVICE_OBJECT DeviceObject,
    _Inout_ PIRP Irp
    );

static NTSTATUS
KbFilterDispatchPower(
    _In_ PDEVICE_OBJECT DeviceObject,
    _Inout_ PIRP Irp
    );

static NTSTATUS
KbFilterDispatchInternalDeviceControl(
    _In_ PDEVICE_OBJECT DeviceObject,
    _Inout_ PIRP Irp
    );

static NTSTATUS
KbFilterDispatchPassThrough(
    _In_ PDEVICE_OBJECT DeviceObject,
    _Inout_ PIRP Irp
    );

static NTSTATUS
KbFilterConnectCompletion(
    _In_ PDEVICE_OBJECT DeviceObject,
    _In_ PIRP Irp,
    _In_opt_ PVOID Context
    );

static NTSTATUS
KbFilterDisconnectCompletion(
    _In_ PDEVICE_OBJECT DeviceObject,
    _In_ PIRP Irp,
    _In_opt_ PVOID Context
    );

static VOID
KbFilterServiceCallback(
    _In_ PDEVICE_OBJECT DeviceObject,
    _In_ PKEYBOARD_INPUT_DATA InputDataStart,
    _In_ PKEYBOARD_INPUT_DATA InputDataEnd,
    _Inout_ PULONG InputDataConsumed
    );

static NTSTATUS
KbFilterCompleteRequest(
    _Inout_ PIRP Irp,
    _In_ NTSTATUS Status
    );

NTSTATUS
DriverEntry(
    _In_ PDRIVER_OBJECT DriverObject,
    _In_ PUNICODE_STRING RegistryPath
    )
{
    ULONG index;

    UNREFERENCED_PARAMETER(RegistryPath);

    WPP_INIT_TRACING(DriverObject, RegistryPath);

    DriverObject->DriverExtension->AddDevice = KbFilterAddDevice;
    DriverObject->DriverUnload = KbFilterUnload;

    for (index = 0; index <= IRP_MJ_MAXIMUM_FUNCTION; index++) {
        DriverObject->MajorFunction[index] = KbFilterDispatchPassThrough;
    }

    DriverObject->MajorFunction[IRP_MJ_PNP] = KbFilterDispatchPnp;
    DriverObject->MajorFunction[IRP_MJ_POWER] = KbFilterDispatchPower;
    DriverObject->MajorFunction[IRP_MJ_INTERNAL_DEVICE_CONTROL] =
        KbFilterDispatchInternalDeviceControl;

    return STATUS_SUCCESS;
}

static VOID
KbFilterUnload(
    _In_ PDRIVER_OBJECT DriverObject
    )
{
    WPP_CLEANUP(DriverObject);
}

static NTSTATUS
KbFilterCompleteRequest(
    _Inout_ PIRP Irp,
    _In_ NTSTATUS Status
    )
{
    Irp->IoStatus.Status = Status;
    IoCompleteRequest(Irp, IO_NO_INCREMENT);
    return Status;
}

static NTSTATUS
KbFilterAddDevice(
    _In_ PDRIVER_OBJECT DriverObject,
    _In_ PDEVICE_OBJECT PhysicalDeviceObject
    )
{
    PDEVICE_OBJECT filterDevice = NULL;
    PFILTER_DEVICE_CONTEXT context;
    NTSTATUS status;

    status = IoCreateDevice(
        DriverObject,
        sizeof(FILTER_DEVICE_CONTEXT),
        NULL,
        FILE_DEVICE_KEYBOARD,
        0,
        FALSE,
        &filterDevice
    );

    if (!NT_SUCCESS(status)) {
        return status;
    }

    context = (PFILTER_DEVICE_CONTEXT)filterDevice->DeviceExtension;
    RtlZeroMemory(context, sizeof(*context));
    KeInitializeSpinLock(&context->ConnectLock);
    IoInitializeRemoveLockEx(
        &context->RemoveLock,
        'KFLt',
        0,
        0,
        sizeof(IO_REMOVE_LOCK)
    );

    status = IoAttachDeviceToDeviceStackSafe(
        filterDevice,
        PhysicalDeviceObject,
        &context->LowerDevice
    );

    if (!NT_SUCCESS(status)) {
        IoDeleteDevice(filterDevice);
        return status;
    }

    filterDevice->Flags |=
        (context->LowerDevice->Flags & (DO_BUFFERED_IO | DO_DIRECT_IO));
    filterDevice->Flags &= ~DO_DEVICE_INITIALIZING;

    return STATUS_SUCCESS;
}

static NTSTATUS
KbFilterDispatchPnp(
    _In_ PDEVICE_OBJECT DeviceObject,
    _Inout_ PIRP Irp
    )
{
    PFILTER_DEVICE_CONTEXT context =
        (PFILTER_DEVICE_CONTEXT)DeviceObject->DeviceExtension;
    UCHAR minorFunction =
        IoGetCurrentIrpStackLocation(Irp)->MinorFunction;
    NTSTATUS status;

    status = IoAcquireRemoveLockEx(
        &context->RemoveLock,
        Irp,
        "",
        1,
        sizeof(IO_REMOVE_LOCK)
    );

    if (!NT_SUCCESS(status)) {
        return KbFilterCompleteRequest(Irp, status);
    }

    IoCopyCurrentIrpStackLocationToNext(Irp);
    status = IoCallDriver(context->LowerDevice, Irp);

    if (minorFunction == IRP_MN_REMOVE_DEVICE) {
        KIRQL oldIrql;

        IoReleaseRemoveLockAndWaitEx(
            &context->RemoveLock,
            Irp,
            sizeof(IO_REMOVE_LOCK)
        );

        KeAcquireSpinLock(&context->ConnectLock, &oldIrql);
        RtlZeroMemory(&context->UpperConnectData,
                      sizeof(context->UpperConnectData));
        context->Connected = FALSE;
        KeReleaseSpinLock(&context->ConnectLock, oldIrql);

        IoDetachDevice(context->LowerDevice);
        IoDeleteDevice(DeviceObject);
    }
    else {
        IoReleaseRemoveLockEx(
            &context->RemoveLock,
            Irp,
            sizeof(IO_REMOVE_LOCK)
        );
    }

    return status;
}

static NTSTATUS
KbFilterDispatchPower(
    _In_ PDEVICE_OBJECT DeviceObject,
    _Inout_ PIRP Irp
    )
{
    PFILTER_DEVICE_CONTEXT context =
        (PFILTER_DEVICE_CONTEXT)DeviceObject->DeviceExtension;
    NTSTATUS status;

    status = IoAcquireRemoveLockEx(
        &context->RemoveLock,
        Irp,
        "",
        1,
        sizeof(IO_REMOVE_LOCK)
    );

    if (!NT_SUCCESS(status)) {
        return KbFilterCompleteRequest(Irp, status);
    }

    IoCopyCurrentIrpStackLocationToNext(Irp);
    status = IoCallDriver(context->LowerDevice, Irp);

    IoReleaseRemoveLockEx(
        &context->RemoveLock,
        Irp,
        sizeof(IO_REMOVE_LOCK)
    );

    return status;
}

static NTSTATUS
KbFilterDispatchPassThrough(
    _In_ PDEVICE_OBJECT DeviceObject,
    _Inout_ PIRP Irp
    )
{
    PFILTER_DEVICE_CONTEXT context =
        (PFILTER_DEVICE_CONTEXT)DeviceObject->DeviceExtension;
    NTSTATUS status;

    status = IoAcquireRemoveLockEx(
        &context->RemoveLock,
        Irp,
        "",
        1,
        sizeof(IO_REMOVE_LOCK)
    );

    if (!NT_SUCCESS(status)) {
        return KbFilterCompleteRequest(Irp, status);
    }

    IoSkipCurrentIrpStackLocation(Irp);
    status = IoCallDriver(context->LowerDevice, Irp);

    IoReleaseRemoveLockEx(
        &context->RemoveLock,
        Irp,
        sizeof(IO_REMOVE_LOCK)
    );

    return status;
}

static NTSTATUS
KbFilterConnectCompletion(
    _In_ PDEVICE_OBJECT DeviceObject,
    _In_ PIRP Irp,
    _In_opt_ PVOID Context
    )
{
    UNREFERENCED_PARAMETER(Context);

    if (!NT_SUCCESS(Irp->IoStatus.Status)) {
        PFILTER_DEVICE_CONTEXT context =
            (PFILTER_DEVICE_CONTEXT)DeviceObject->DeviceExtension;
        KIRQL oldIrql;

        KeAcquireSpinLock(&context->ConnectLock, &oldIrql);
        RtlZeroMemory(&context->UpperConnectData,
                      sizeof(context->UpperConnectData));
        context->Connected = FALSE;
        KeReleaseSpinLock(&context->ConnectLock, oldIrql);
    }

    {
        PFILTER_DEVICE_CONTEXT context =
            (PFILTER_DEVICE_CONTEXT)DeviceObject->DeviceExtension;

        IoReleaseRemoveLockEx(
            &context->RemoveLock,
            Irp,
            sizeof(IO_REMOVE_LOCK)
        );
    }

    return STATUS_SUCCESS;
}

static NTSTATUS
KbFilterDisconnectCompletion(
    _In_ PDEVICE_OBJECT DeviceObject,
    _In_ PIRP Irp,
    _In_opt_ PVOID Context
    )
{
    UNREFERENCED_PARAMETER(Context);

    if (NT_SUCCESS(Irp->IoStatus.Status)) {
        PFILTER_DEVICE_CONTEXT context =
            (PFILTER_DEVICE_CONTEXT)DeviceObject->DeviceExtension;
        KIRQL oldIrql;

        KeAcquireSpinLock(&context->ConnectLock, &oldIrql);
        context->Connected = FALSE;
        KeReleaseSpinLock(&context->ConnectLock, oldIrql);
    }

    {
        PFILTER_DEVICE_CONTEXT context =
            (PFILTER_DEVICE_CONTEXT)DeviceObject->DeviceExtension;

        IoReleaseRemoveLockEx(
            &context->RemoveLock,
            Irp,
            sizeof(IO_REMOVE_LOCK)
        );
    }

    return STATUS_SUCCESS;
}

static NTSTATUS
KbFilterDispatchInternalDeviceControl(
    _In_ PDEVICE_OBJECT DeviceObject,
    _Inout_ PIRP Irp
    )
{
    PFILTER_DEVICE_CONTEXT context =
        (PFILTER_DEVICE_CONTEXT)DeviceObject->DeviceExtension;
    PIO_STACK_LOCATION stack = IoGetCurrentIrpStackLocation(Irp);
    ULONG ioControlCode =
        stack->Parameters.DeviceIoControl.IoControlCode;
    NTSTATUS status;
    BOOLEAN completeRequest = FALSE;
    BOOLEAN completionScheduled = FALSE;

    status = IoAcquireRemoveLockEx(
        &context->RemoveLock,
        Irp,
        "",
        1,
        sizeof(IO_REMOVE_LOCK)
    );

    if (!NT_SUCCESS(status)) {
        return KbFilterCompleteRequest(Irp, status);
    }

    if (ioControlCode == IOCTL_INTERNAL_KEYBOARD_CONNECT) {
        PCONNECT_DATA connectData =
            (PCONNECT_DATA)stack->Parameters.DeviceIoControl
                .Type3InputBuffer;
        KIRQL oldIrql;

        if (connectData == NULL || connectData->ClassService == NULL) {
            status = STATUS_INVALID_PARAMETER;
            completeRequest = TRUE;
            goto Exit;
        }

        KeAcquireSpinLock(&context->ConnectLock, &oldIrql);

        if (context->Connected) {
            KeReleaseSpinLock(&context->ConnectLock, oldIrql);
            status = STATUS_SHARING_VIOLATION;
            completeRequest = TRUE;
            goto Exit;
        }

        context->UpperConnectData = *connectData;
        context->Connected = TRUE;
        connectData->ClassDeviceObject = DeviceObject;

#pragma warning(push)
#pragma warning(disable:4152)
        connectData->ClassService = KbFilterServiceCallback;
#pragma warning(pop)

        KeReleaseSpinLock(&context->ConnectLock, oldIrql);
    }

    IoCopyCurrentIrpStackLocationToNext(Irp);

    if (ioControlCode == IOCTL_INTERNAL_KEYBOARD_CONNECT) {
        IoSetCompletionRoutine(
            Irp,
            KbFilterConnectCompletion,
            DeviceObject,
            TRUE,
            TRUE,
            TRUE
        );
        completionScheduled = TRUE;
    }
    else if (ioControlCode == IOCTL_INTERNAL_KEYBOARD_DISCONNECT) {
        IoSetCompletionRoutine(
            Irp,
            KbFilterDisconnectCompletion,
            DeviceObject,
            TRUE,
            TRUE,
            TRUE
        );
        completionScheduled = TRUE;
    }

    status = IoCallDriver(context->LowerDevice, Irp);

Exit:
    if (!completionScheduled) {
        IoReleaseRemoveLockEx(
            &context->RemoveLock,
            Irp,
            sizeof(IO_REMOVE_LOCK)
        );
    }

    if (completeRequest) {
        return KbFilterCompleteRequest(Irp, status);
    }

    return status;
}

static VOID
KbFilterServiceCallback(
    _In_ PDEVICE_OBJECT DeviceObject,
    _In_ PKEYBOARD_INPUT_DATA InputDataStart,
    _In_ PKEYBOARD_INPUT_DATA InputDataEnd,
    _Inout_ PULONG InputDataConsumed
    )
{
    PFILTER_DEVICE_CONTEXT context =
        (PFILTER_DEVICE_CONTEXT)DeviceObject->DeviceExtension;
    PDEVICE_OBJECT classDeviceObject = NULL;
    PSERVICE_CALLBACK_ROUTINE classService = NULL;
    PKEYBOARD_INPUT_DATA current;
    KIRQL oldIrql;
    NTSTATUS lockStatus;
    BOOLEAN removeLockAcquired;

    lockStatus = IoAcquireRemoveLockEx(
        &context->RemoveLock,
        InputDataStart,
        "",
        1,
        sizeof(IO_REMOVE_LOCK)
    );

    if (!NT_SUCCESS(lockStatus)) {
        *InputDataConsumed =
            (ULONG)(InputDataEnd - InputDataStart);
        return;
    }
    removeLockAcquired = TRUE;

    __try {
        for (current = InputDataStart;
             current < InputDataEnd;
             current++) {
            TraceEvents(
                TRACE_LEVEL_VERBOSE,
                TRACE_KEYBOARD,
                "MakeCode=0x%04X Flags=0x%04X UnitId=0x%04X",
                (ULONG)current->MakeCode,
                (ULONG)current->Flags,
                (ULONG)current->UnitId
            );
        }
    }
    __except (EXCEPTION_EXECUTE_HANDLER) {
        /* Falha no diagnóstico não interrompe a entrega das teclas. */
    }

    KeAcquireSpinLock(&context->ConnectLock, &oldIrql);

    classDeviceObject = context->UpperConnectData.ClassDeviceObject;
    classService =
        (PSERVICE_CALLBACK_ROUTINE)(ULONG_PTR)
        context->UpperConnectData.ClassService;

    KeReleaseSpinLock(&context->ConnectLock, oldIrql);

    if (classService != NULL) {
        classService(
            classDeviceObject,
            InputDataStart,
            InputDataEnd,
            InputDataConsumed
        );
    }
    else {
        *InputDataConsumed =
            (ULONG)(InputDataEnd - InputDataStart);
    }

    if (removeLockAcquired) {
        IoReleaseRemoveLockEx(
            &context->RemoveLock,
            InputDataStart,
            sizeof(IO_REMOVE_LOCK)
        );
    }
}
