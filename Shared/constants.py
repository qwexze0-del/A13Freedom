"""Target hardware and OS profile constants for iPhone 11 (Apple A13 Bionic)."""

from dataclasses import dataclass


@dataclass(frozen=True)
class TargetHardwareProfile:
    """Immutable reference parameters of the research target device."""

    marketing_name: str
    product_type: str
    board_config: str
    soc_name: str
    soc_codename: str
    cpu_architecture: str
    performance_cores: str
    efficiency_cores: str
    ram_gb: int
    page_protection: str
    target_ios: str


TARGET_DEVICE = TargetHardwareProfile(
    marketing_name="iPhone 11",
    product_type="iPhone12,1",
    board_config="N104AP",
    soc_name="Apple A13 Bionic",
    soc_codename="T8030",
    cpu_architecture="arm64e",
    performance_cores="2x Lightning",
    efficiency_cores="4x Thunder",
    ram_gb=4,
    page_protection="PPL (Page Protection Layer)",
    target_ios="26.3.1",
)
